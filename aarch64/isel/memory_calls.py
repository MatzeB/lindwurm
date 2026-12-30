"""`llvm.memcpy`, `llvm.memmove` and `llvm.memset` before the leaf check
(`lower_aarch64_memory_calls()`): small constant sizes as loads and stores,
the rest as calls of the C library's routines.

After user vector accesses have been refused, COPY_TYPE carries 16
bytes from a load or a byte splat to stores. Q copies use the shared planner and the
same state edges as scalar ones. A last chunk can overlap its predecessor.
Volatile ones are calls, as LLVM
lowers those it does not expand; under `strict-align` every call stays one.
The `.inline` variants, which must not call the library, stay refused.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import (
    I_Constant,
    I_InsertElement,
    I_ShuffleVector,
    I_Store,
    I_UndefValue,
    LLVMValueType,
)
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
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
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


def fill_byte(value: Value) -> int | Value | None:
    """The two splats built by lower_memops._fill and the zero chunk
    from a constant source. No general vector expression is selected."""
    if value.owner.name is I_Constant:
        literal = g.payload(value)
        if isinstance(literal, ConstantAggregateZero):
            return 0
        if isinstance(literal, ConstantVector):
            first = literal.operands[0]
            if isinstance(first, ConstantInt) and all(
                isinstance(c, ConstantInt) and c.value == first.value
                for c in literal.operands
            ):
                return first.value & 255
    if value.owner.name is I_ShuffleVector:
        inserted = g.input_value(value, 0)
        if (
            inserted.owner.name is I_InsertElement
            and g.int_constant(g.input_value(inserted, 2)) == 0
            and g.vector_mask(value) == (0,) * 16
        ):
            return g.input_value(inserted, 1)
    return None


def fill_operation(op: Operation) -> bool:
    """Only stores read a splat. The insert, undef and mask have no
    independent register value."""
    if op.name not in (I_Constant, I_UndefValue, I_InsertElement, I_ShuffleVector):
        return False
    v = op.results[0]
    if is_q_copy(v) and fill_byte(v) is not None:
        readers = (I_Store,)
    elif op.name is I_UndefValue and is_q_copy(v):
        readers = (I_ShuffleVector, I_InsertElement)
    elif (op.name is I_InsertElement and is_q_copy(v)) or (
        op.name is I_Constant
        and g.value_type(v) == VectorType(IntegerType(32), 16)
        and isinstance(g.payload(v), ConstantAggregateZero)
    ):
        readers = (I_ShuffleVector,)
    else:
        return False
    return bool(v.uses) and all(
        isinstance(u, OpOperand) and u.owner.name in readers for u in v.uses
    )


_Q_EXPANSION = MemoryLoweringPolicy(
    max_bytes=512,
    max_set_stores=32,
    accesses=(MemOpAccess(COPY_TYPE), *SCALAR_ACCESSES),
    max_copy_stores=16,
    allow_overlap=True,
)
_SMALL_Q_EXPANSION = MemoryLoweringPolicy(
    max_bytes=128,
    max_set_stores=8,
    accesses=_Q_EXPANSION.accesses,
    max_copy_stores=4,
    allow_overlap=True,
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
