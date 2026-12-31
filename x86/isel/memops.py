"""Choose memory expansion types from implemented x86 features and tuning.

LLVM's getOptimalMemOpType and store budgets guide this policy. See
doc/x86_isel.md for the comparison with LLVM.

`x86_memory_intrinsic_rule()` expands memcpy, memmove and memset, with
64-byte accesses for the memory that the function accesses that way.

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

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import lower_memops
from isel import matchers as g
from isel.generic_build import build_values
from isel.lower_memops import SCALAR_ACCESSES, MemOpAccess, MemoryLoweringPolicy
from isel.masked_memory import MaskedAccess, MaskedKind, MaskedMemoryLegality
from isel.memcmp import MemCmpPolicy
from isel.pointer_classes import PointerClasses, is_pointer, pointer_classes
from isel.rewrite import RewriteContext, RewriteRule
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_double, typ_float
from mir.mifunction import MIFunction
from mir.mistate import input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.isel.vector import zmm_registers
from x86.policy import X86Policy

# What may take a pointer to memory it reads or writes as a vector.
_ACCESSES = frozenset((ops.I_Load, ops.I_Store, ops.I_Call, ops.I_BuiltinCall))
# The widest load the loaded-bytes combine of vector legalization makes.
COMBINED_LOAD_BYTES = 32


def x86_memory_intrinsic_rule(
    policy: X86Policy, function: MIFunction, *, parallel_loads: bool
) -> RewriteRule[RewriteContext]:
    """Expands `llvm.memcpy`, `memmove` and `memset`, with 64-byte accesses
    where `function` also accesses the object with vectors of 512 bits.

    A load of 64 bytes does not get them from two 32-byte stores in the
    store buffer, it waits until both have retired. LLVM decides by the CPU
    alone: 64 bytes wherever it prefers 512 bits, never on Skylake. Here a
    function without such accesses never starts to use ZMM registers for
    its copies, and one with them gets its 64-byte stores on Skylake too.
    Not seen are accesses in a caller or callee, and those through a
    pointer that was itself loaded."""
    narrow = memory_lowering_policy(policy)
    if not zmm_registers(policy) or not _has_512_bit_vectors(function):
        return lower_memops.memory_intrinsic_rule(narrow, parallel_loads=parallel_loads)
    classes = pointer_classes(function)
    return RewriteRule(
        partial(
            _rewrite_memory_intrinsic,
            narrow=narrow,
            wide=memory_lowering_policy(policy, wide=True),
            classes=classes,
            wide_classes=_wide_classes(function, classes),
            parallel_loads=parallel_loads,
        ),
        callee_prefixes=lower_memops.MEMORY_INTRINSICS,
    )


def _rewrite_memory_intrinsic(
    ctx: RewriteContext,
    call: Operation,
    narrow: MemoryLoweringPolicy,
    wide: MemoryLoweringPolicy,
    classes: PointerClasses,
    wide_classes: frozenset[object],
    *,
    parallel_loads: bool,
) -> bool:
    found = any(
        is_pointer(argument) and classes.find(argument) in wide_classes
        for argument in g.call_arguments(call)
    )
    return lower_memops.rewrite_memory_intrinsic(
        ctx, call, wide if found else narrow, parallel_loads=parallel_loads
    )


def _wide_classes(function: MIFunction, classes: PointerClasses) -> frozenset[object]:
    """The classes of the pointers that a load, store or call takes together
    with a vector of 512 bits or more, or for one."""
    layout = function.data_layout
    found: set[object] = set()
    for block in function:
        for operation in block:
            if operation.name not in _ACCESSES:
                continue
            values = [operand.value for operand in operation.operands]
            if any(_is_512_bit(v, layout) for v in (*values, *operation.results)):
                found.update(classes.find(v) for v in values if is_pointer(v))
    return frozenset(found)


def _has_512_bit_vectors(function: MIFunction) -> bool:
    """Whether a value of `function` is a fixed vector of 512 bits or more.
    The `min-legal-vector-width` attribute does not say: without it LLVM
    assumes 512, and inlining keeps it when the vectors are gone."""
    layout = function.data_layout
    return any(
        _is_512_bit(value, layout)
        for block in function
        for values in (block.arguments, *(op.results for op in block))
        for value in values
    )


def _is_512_bit(value: Value, layout: DataLayout) -> bool:
    return (
        value.type is not type_state
        and isinstance(typ := g.value_type(value), VectorType)
        and not typ.scalable
        and layout.size_in_bits(typ) >= 512
    )


def memory_lowering_policy(
    policy: X86Policy, *, wide: bool = False
) -> MemoryLoweringPolicy:
    """As LLVM's `getOptimalMemOpType()` without its 64-byte vectors:
    32-byte ones with AVX unless the CPU prefers 128-bit ones, 16-byte ones
    with SSE2, at any alignment unless unaligned accesses of that width are
    slow. `wide` offers 64-byte vectors first, for the memory that
    `x86_memory_intrinsic_rule()` finds accessed that way."""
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
        zmm = ()
        if wide:
            # Byte lanes in a ZMM register are AVX512BW's.
            lane = element if X86Feature.FeatureBWI in features else IntegerType(32)
            zmm = (MemOpAccess(VectorType(lane, 512 // lane.bits), alignment),)
        accesses = (
            *zmm,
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
    and VL also keep byte and word accesses.

    An odd number of lanes is asked for again widened to the next power of
    two, the added lanes masked off, as LLVM widens them. A variable mask
    takes that wherever the widened access is legal, as each of its lanes
    would need a branch. A constant mask takes it only with AVX-512, which
    masks with a k register made by one `kmov` of an immediate, and only
    where some 128-bit chunk holds two active lanes or more: otherwise
    each masked piece reads a single lane, which a scalar load does with
    less. Without AVX-512 a constant mask keeps its scalar accesses, a
    vector mask constant costing more than they do. Nor does a constant
    mask whose active lanes complete a byte tiling that the loaded-bytes
    combine of vector legalization reads as one plain load
    (`access.byte_tiling`, up to `COMBINED_LOAD_BYTES`)."""
    if X86Feature.FeatureAVX not in features:
        return False
    if access.widened and access.mask is not None:
        if (X86Feature.FeatureAVX512 | X86Feature.FeatureVLX) not in features:
            return False
        if 0 < access.byte_tiling <= COMBINED_LOAD_BYTES:
            return False
        element = access.typ.element_type
        bits = element.bits if isinstance(element, IntegerType) else 64
        bits = 32 if element is typ_float else bits
        chunk = max(1, 128 // bits)
        mask = access.mask
        if all(
            sum(mask[start : start + chunk]) < 2 for start in range(0, len(mask), chunk)
        ):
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
