"""Choose memory expansion types from implemented x86 features and tuning.

LLVM's getOptimalMemOpType and store budgets guide this policy. Our selector
currently supports one XMM per vector, so AVX features do not enable wider
types yet. See doc/x86_isel.md for the comparison with LLVM.

`masked_memory_legality()` is the hook of `expand_masked_memory()`: the
masked loads, stores, gathers and scatters that x86 selects as they are,
after LLVM's `X86TTIImpl::isLegalMaskedLoad` and `isLegalMaskedGather`.
"""

from __future__ import annotations

from functools import partial

from isel.lower_memops import SCALAR_ACCESSES, MemOpAccess, MemoryLoweringPolicy
from isel.masked_memory import MaskedAccess, MaskedKind, MaskedMemoryLegality
from llvm_ir.types import IntegerType, VectorType
from x86.gen.features import X86Feature
from x86.policy import X86Policy


def memory_lowering_policy(policy: X86Policy) -> MemoryLoweringPolicy:
    accesses = SCALAR_ACCESSES
    required = X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        alignment = 16 if X86Feature.TuningSlowUAMem16 in policy.features else 1
        # Dword splats use the SSE2 shuffle supported by our selector; byte
        # shuffles currently expand into masks/shifts per lane.
        accesses = (MemOpAccess(VectorType(IntegerType(32), 4), alignment), *accesses)
    return MemoryLoweringPolicy(
        max_bytes=policy.memory_inline_max_bytes,
        accesses=accesses,
        max_copy_stores=policy.memory_inline_max_stores,
        max_set_stores=policy.memset_inline_max_stores,
        allow_overlap=True,
    )


def masked_memory_legality(policy: X86Policy) -> MaskedMemoryLegality:
    return partial(_legal_masked, policy.features)


def _legal_masked(features: X86Feature, access: MaskedAccess) -> bool:
    if access.kind in (MaskedKind.LOAD, MaskedKind.STORE):
        return _legal_masked_load_store(features, access)
    return _legal_gather_scatter(features, access)


def _legal_masked_load_store(_features: X86Feature, _access: MaskedAccess) -> bool:
    """`VMASKMOVPS`/`VMASKMOVPD` and `VPMASKMOVD`/`VPMASKMOVQ`; not selected
    yet."""
    return False


def _legal_gather_scatter(_features: X86Feature, _access: MaskedAccess) -> bool:
    """`VGATHERDPS` and the other AVX2 gathers; not selected yet. x86 has
    scatters only with AVX-512."""
    return False
