"""Choose memory expansion types from implemented x86 features and tuning.

LLVM's getOptimalMemOpType and store budgets guide this policy. Our selector
currently supports one XMM per vector, so AVX features do not enable wider
types yet. See doc/x86_isel.md for the comparison with LLVM.
"""

from __future__ import annotations

from isel.lower_memops import SCALAR_ACCESSES, MemOpAccess, MemoryLoweringPolicy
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
