"""`llvm.memcpy`, `llvm.memmove` and `llvm.memset` before the leaf check
(`lower_aarch64_memory_calls()`): small constant sizes as loads and stores,
the rest as calls of the C library's routines.

The expansion takes llc's limits without NEON, as no vector register is
used yet: 16 stores for a copy or move, 32 for a set, of at most 8 bytes,
the last one overlapping the one before. Volatile ones are calls, as LLVM
lowers those it does not expand; under `strict-align` every call stays one.
The `.inline` variants, which must not call the library, stay refused.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import matchers as g
from isel.libcalls import expand_memory_intrinsic
from isel.lower_memops import (
    MEMORY_INTRINSICS,
    SCALAR_ACCESSES,
    MemoryLoweringPolicy,
    lower_memory_intrinsics,
)
from isel.rewrite import RewriteContext, RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import replace_call
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction

from ..policy import AArch64Policy


def _memory_call(_ctx: RewriteContext, operation: Operation) -> bool:
    if g.call_properties(operation).bundles:
        return False
    call = expand_memory_intrinsic(
        operation,
        size_type=IntegerType(64),
        int_type=IntegerType(32),
        allow_volatile=True,
    )
    if call is None:
        return False
    replace_call(operation, call)
    return True


_EXPANSION = MemoryLoweringPolicy(
    max_bytes=256,
    accesses=SCALAR_ACCESSES,
    max_copy_stores=16,
    max_set_stores=32,
    allow_overlap=True,
)

_RULES = rewrites_of(RewriteRule(_memory_call, callee_prefixes=MEMORY_INTRINSICS))


def lower_aarch64_memory_calls(function: MIFunction) -> None:
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    if "strict-align" not in policy.features:
        lower_memory_intrinsics(function, _EXPANSION)
    apply_rewrites(_RULES, RewriteContext(function))
