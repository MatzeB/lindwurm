"""Choose and run generic call rewrites at the x86 preparation boundaries.

Libcalls and memory comparisons run before tail-return duplication, which must
see both their remaining cold calls and unexpanded tail memory intrinsics.
Memory and masked-memory rewrites follow it. Each stage runs its families
in that order, each with its own call snapshot and registry, sharing one
context and so one block-name allocator.
"""

from __future__ import annotations

from isel.masked_memory import masked_memory_rules
from isel.math_intrinsics import math_intrinsic_rules
from isel.memcmp import memcmp_rules
from isel.partial_libcalls import partial_libcall_rule
from isel.quad import lower_fp128
from isel.rewrite import RewriteContext, Rewrites, rewrite_calls, rewrites_of
from mir.mifunction import MIFunction
from x86.isel.gather_intrinsics import (
    avx512_gather_intrinsic_rule,
    gather_intrinsic_rule,
)
from x86.isel.generic_intrinsics import generic_intrinsic_rule
from x86.isel.lower_generic import R_EXPAND_IS_FPCLASS_F80, x86_fast_sqrt
from x86.isel.masked_byte_gather import masked_byte_gather_rule
from x86.isel.masked_conversions import (
    classify_rule,
    masked_conversion_rule,
    narrow_masked_bfloat_rule,
)
from x86.isel.maskmov_intrinsics import maskmov_intrinsic_rule
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    unaligned_load_rule,
    x86_memory_intrinsic_rule,
)
from x86.isel.pmaddubsw import pmaddubsw_rule
from x86.isel.wide_intrinsics import split_wide_intrinsic_rule
from x86.policy import X86Policy


def x86_rewrite_libcalls(function: MIFunction, policy: X86Policy) -> bool:
    """Rewrite the math intrinsics that change while their types are whole
    (isel/math_intrinsics.py), `fp128` arithmetic into libcalls
    (isel/quad.py), scalar libcalls, then memcmp, before duplicating tail
    returns."""
    changed = _rewrite_families(
        function,
        rewrites_of(*math_intrinsic_rules(for_size=not policy.long_powi_products)),
    )
    changed = lower_fp128(function) or changed
    return (
        _rewrite_families(
            function,
            rewrites_of(partial_libcall_rule(x86_fast_sqrt)),
            rewrites_of(*memcmp_rules(memcmp_policy(policy))),
        )
        or changed
    )


def x86_rewrite_memory_calls(
    function: MIFunction, policy: X86Policy, parallel_loads: bool = True
) -> bool:
    """Expand memory intrinsics, then masked accesses, after tail returns,
    taking the AVX masked moves and the AVX-512 gathers as `llvm.masked.*`
    (x86/isel/maskmov_intrinsics.py, x86/isel/gather_intrinsics.py), the
    masked AVX-512 conversions to their canonical form
    (x86/isel/masked_conversions.py) and the AVX2 gather intrinsics as `g.gather`
    (x86/isel/gather_intrinsics.py) and gathering the bytes of wide masked
    byte loads through ZMM pieces first where the CPU can
    (x86/isel/masked_byte_gather.py); then rewrite `lddqu`,
    constant PMADDUBSW and lane-independent ZMM intrinsics."""
    return _rewrite_families(
        function,
        rewrites_of(
            x86_memory_intrinsic_rule(policy, function, parallel_loads=parallel_loads)
        ),
        rewrites_of(
            maskmov_intrinsic_rule(policy),
            avx512_gather_intrinsic_rule(policy),
            masked_conversion_rule(policy),
            classify_rule(policy),
            narrow_masked_bfloat_rule(),
            generic_intrinsic_rule(policy),
            R_EXPAND_IS_FPCLASS_F80,
        ),
        rewrites_of(
            gather_intrinsic_rule(policy),
            masked_byte_gather_rule(policy),
            *masked_memory_rules(masked_memory_legality(policy)),
        ),
        rewrites_of(
            unaligned_load_rule(policy),
            pmaddubsw_rule(policy),
            split_wide_intrinsic_rule(policy),
        ),
    )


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
