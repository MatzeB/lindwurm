"""`llvm.memcpy`, `llvm.memmove` and `llvm.memset` before the leaf check
(`lower_aarch64_memory_calls()`): small constant sizes as loads and stores,
the rest as calls of the C library's routines.

COPY_TYPE carries 16
bytes from a load or a byte splat to stores. Q copies use the shared planner and the
same state edges as scalar ones. A last chunk can overlap its predecessor.
Volatile ones are calls, as LLVM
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
    MemOpAccess,
    MemoryLoweringPolicy,
    memory_intrinsic_routine,
    rewrite_memory_intrinsic,
)
from isel.rewrite import RewriteContext, RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import replace_call
from llvm_ir.types import IntegerType, VectorType
from mir.mifunction import MIFunction

from ..operands import encode_logical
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


def immediate_store(number: int, bits: int) -> bool:
    """Whether a chunk of a copy from constant data is cheaper as an
    immediate than loaded, as LLVM's shouldConvertConstantLoadToIntImm():
    zero, a logical immediate, or a value whose significant bits, or those
    of its complement, number up to 48 (MOVZ or MOVN and up to two MOVK)."""
    mask = (1 << bits) - 1
    if not number or encode_logical(number & mask, max(bits, 32)) is not None:
        return True
    if number < 0:
        number = ~number
    if bits == 32:
        number &= mask
    return number.bit_length() <= 48


_EXPANSION = MemoryLoweringPolicy(
    max_bytes=256,
    accesses=SCALAR_ACCESSES,
    max_copy_stores=16,
    max_set_stores=32,
    allow_overlap=True,
    immediate=immediate_store,
)

COPY_TYPE = VectorType(IntegerType(8), 16)


_Q_EXPANSION = MemoryLoweringPolicy(
    max_bytes=512,
    max_set_stores=32,
    accesses=(MemOpAccess(COPY_TYPE), *SCALAR_ACCESSES),
    max_copy_stores=16,
    allow_overlap=True,
    immediate=immediate_store,
)
_SMALL_Q_EXPANSION = MemoryLoweringPolicy(
    max_bytes=128,
    max_set_stores=8,
    accesses=_Q_EXPANSION.accesses,
    max_copy_stores=4,
    allow_overlap=True,
    immediate=immediate_store,
)


def _expand(ctx: RewriteContext, op: Operation) -> bool:
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    if "strict-align" in policy.features:
        return False
    expansion = _EXPANSION
    if policy.neon and not fast_tls(ctx.function) and memory_intrinsic_routine(op, 64):
        _, source, length, _ = g.call_arguments(op)
        # XZR needs no explicit fill value and STP stores 16 bytes.
        if g.int_constant(source) != 0 or (g.int_constant(length) or 0) >= 32:
            expansion = _SMALL_Q_EXPANSION if policy.optimize_size else _Q_EXPANSION
    return rewrite_memory_intrinsic(ctx, op, expansion, parallel_loads=True)


_RULES = rewrites_of(
    RewriteRule(_expand, callee_prefixes=MEMORY_INTRINSICS),
    RewriteRule(_memory_call, callee_prefixes=MEMORY_INTRINSICS),
)


def lower_aarch64_memory_calls(function: MIFunction) -> None:
    apply_rewrites(_RULES, RewriteContext(function))
