"""Choose and run generic call rewrites at the x86 preparation boundaries.

Libcalls and memory comparisons run before tail-return duplication, which must
see both their remaining cold calls and unexpanded tail memory intrinsics.
Memory and masked-memory rewrites follow it. Each stage uses the shared call
snapshot runner; family priorities preserve expansion and block-naming order
within that boundary.
"""

from __future__ import annotations

from isel.lower_memops import register_memory_intrinsics
from isel.masked_memory import register_masked_memory
from isel.memcmp import register_memcmp
from isel.partial_libcalls import register_partial_libcalls
from isel.rewriter import RewriteContext, Rewrites, rewrite_calls
from mir.mifunction import MIFunction
from x86.isel.lower_generic import x86_fast_sqrt
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    memory_lowering_policy,
)
from x86.policy import X86Policy


def x86_rewrite_libcalls(function: MIFunction, policy: X86Policy) -> bool:
    """Rewrite scalar libcalls, then memcmp, before duplicating tail returns."""
    rewrites = Rewrites[RewriteContext]()
    register_partial_libcalls(rewrites, x86_fast_sqrt, priority=0)
    register_memcmp(rewrites, memcmp_policy(policy), priority=1)
    return rewrite_calls(function, rewrites)


def x86_rewrite_memory_calls(
    function: MIFunction, policy: X86Policy, parallel_loads: bool = True
) -> bool:
    """Expand memory intrinsics, then masked accesses, after tail returns."""
    rewrites = Rewrites[RewriteContext]()
    register_memory_intrinsics(
        rewrites,
        memory_lowering_policy(policy),
        parallel_loads=parallel_loads,
        priority=0,
    )
    register_masked_memory(rewrites, masked_memory_legality(policy), priority=1)
    return rewrite_calls(function, rewrites)
