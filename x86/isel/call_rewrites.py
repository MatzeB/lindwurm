"""Register the generic call rewrites selected by the x86 backend.

Family priorities preserve the old expansion/block-creation order. The generic
pass still collects calls once; other targets can select different families or
policies without teaching its dispatcher about their instructions.
"""

from __future__ import annotations

from isel.lower_memops import register_memory_intrinsics
from isel.masked_memory import register_masked_memory
from isel.memcmp import register_memcmp
from isel.partial_libcalls import register_partial_libcalls
from isel.rewriter import RewriteContext, Rewrites
from x86.isel.lower_generic import x86_fast_sqrt
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    memory_lowering_policy,
)
from x86.policy import X86Policy


def x86_call_rewrites(
    policy: X86Policy, parallel_loads: bool = True
) -> Rewrites[RewriteContext]:
    """Scalar libcalls, comparisons, memory intrinsics, then masked accesses."""
    rewrites = Rewrites[RewriteContext]()
    register_partial_libcalls(rewrites, x86_fast_sqrt, priority=0)
    register_memcmp(rewrites, memcmp_policy(policy), priority=1)
    register_memory_intrinsics(
        rewrites,
        memory_lowering_policy(policy),
        parallel_loads=parallel_loads,
        priority=2,
    )
    register_masked_memory(rewrites, masked_memory_legality(policy), priority=3)
    return rewrites
