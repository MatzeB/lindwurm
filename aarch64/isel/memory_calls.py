"""`llvm.memcpy`, `llvm.memmove` and `llvm.memset` before the leaf check
(`lower_aarch64_memory_calls()`): small constant sizes as loads and stores,
the rest as calls of the C library's routines.

After user vector accesses have been refused, COPY_TYPE carries 16
bytes from a load to stores. Q copies use the shared planner and the
same state edges as scalar ones. A last chunk can overlap its predecessor.
Volatile ones are calls, as LLVM
lowers those it does not expand; under `strict-align` every call stays one.
The `.inline` variants, which must not call the library, stay refused.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import LLVMValueType
from isel.libcalls import expand_memory_intrinsic
from isel.lower_memops import (
    MEMORY_INTRINSICS,
    SCALAR_ACCESSES,
    MemOpAccess,
    MemoryLoweringPolicy,
    memory_intrinsic_routine,
    rewrite_memory_intrinsic,
)
from isel.rewrite import RewriteContext, RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import replace_call
from llvm_ir.types import IntegerType, VectorType
from mir.mifunction import MIFunction

from ..policy import AArch64Policy
from ..thread_local import fast_tls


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

COPY_TYPE = VectorType(IntegerType(8), 16)


def is_q_copy(value: Value) -> bool:
    return isinstance(value.type, LLVMValueType) and value.type.llvm_type == COPY_TYPE


_Q_COPIES = MemoryLoweringPolicy(
    max_bytes=256,
    accesses=(MemOpAccess(COPY_TYPE), *SCALAR_ACCESSES),
    max_copy_stores=16,
    allow_overlap=True,
)
_SMALL_Q_COPIES = MemoryLoweringPolicy(
    max_bytes=64,
    accesses=_Q_COPIES.accesses,
    max_copy_stores=4,
    allow_overlap=True,
)


def _expand(ctx: RewriteContext, op: Operation) -> bool:
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    if "strict-align" in policy.features:
        return False
    expansion = _EXPANSION
    if (
        policy.neon
        and not fast_tls(ctx.function)
        and memory_intrinsic_routine(op, 64) in ("memcpy", "memmove")
        # Keep the immediate stores for constant sources. A zero vector
        # constant would need a splat instead of a Q load.
        and g.constant_source(g.call_arguments(op)[1], ctx.function.data_layout) is None
    ):
        expansion = _SMALL_Q_COPIES if policy.optimize_size else _Q_COPIES
    return rewrite_memory_intrinsic(ctx, op, expansion, parallel_loads=True)


_RULES = rewrites_of(
    RewriteRule(_expand, callee_prefixes=MEMORY_INTRINSICS),
    RewriteRule(_memory_call, callee_prefixes=MEMORY_INTRINSICS),
)


def lower_aarch64_memory_calls(function: MIFunction) -> None:
    apply_rewrites(_RULES, RewriteContext(function))
