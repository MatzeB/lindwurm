"""Choose and run generic call rewrites at the x86 preparation boundaries.

Libcalls and memory comparisons run before tail-return duplication, which must
see both their remaining cold calls and unexpanded tail memory intrinsics.
Memory and masked-memory rewrites follow it. Each stage runs its families
in that order, each with its own call snapshot and registry, sharing one
context and so one block-name allocator.
"""

from __future__ import annotations

from isel.lower_memops import register_memory_intrinsics
from isel.masked_memory import register_masked_memory
from isel.memcmp import register_memcmp
from isel.partial_libcalls import register_partial_libcalls
from isel.rewrite import RewriteContext, Rewrites, rewrite_calls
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
    libcalls = Rewrites[RewriteContext]()
    register_partial_libcalls(libcalls, x86_fast_sqrt)
    memcmp = Rewrites[RewriteContext]()
    register_memcmp(memcmp, memcmp_policy(policy))
    return _rewrite_families(function, libcalls, memcmp)


def x86_rewrite_memory_calls(
    function: MIFunction, policy: X86Policy, parallel_loads: bool = True
) -> bool:
    """Expand memory intrinsics, then masked accesses, after tail returns."""
    memory = Rewrites[RewriteContext]()
    register_memory_intrinsics(
        memory, memory_lowering_policy(policy), parallel_loads=parallel_loads
    )
    masked = Rewrites[RewriteContext]()
    register_masked_memory(masked, masked_memory_legality(policy))
    return _rewrite_families(function, memory, masked)


def _rewrite_families(
    function: MIFunction, *families: Rewrites[RewriteContext]
) -> bool:
    """Each family's call snapshot after the one before has run; the context,
    and with it the block names, is theirs together."""
    ctx = RewriteContext(function)
    changed = False
    for rewrites in families:
        changed |= rewrite_calls(rewrites, ctx)
    return changed
