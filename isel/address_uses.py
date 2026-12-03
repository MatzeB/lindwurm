"""Recognize pointers whose constant-offset descendants only address memory."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BuiltinCallProperties
from isel.masked_memory import masked_address_operand

# The intrinsics whose first argument is an address their instruction
# takes as its memory operand: the prefetch, and the cache-line and MXCSR
# operations of x86 (x86/isel/_isel_cache_state.py).
_ADDRESSING_INTRINSICS = frozenset(
    (
        "llvm.prefetch.p0",
        "llvm.x86.sse2.clflush",
        "llvm.x86.clflushopt",
        "llvm.x86.clwb",
        "llvm.x86.cldemote",
        "llvm.x86.prefetchrs",
        "llvm.x86.sse.ldmxcsr",
        "llvm.x86.sse.stmxcsr",
    )
)


def call_address_operand(operation: Operation) -> int | None:
    """The operand number of the address that an intrinsic call accesses in
    its address mode, as a load does: a masked load or store, a prefetch, a
    cache-line flush. None for anything else."""
    number = masked_address_operand(operation)
    if (
        number is None
        and operation.name is generic_ops.I_BuiltinCall
        and operation.props(BuiltinCallProperties).callee_name in _ADDRESSING_INTRINSICS
    ):
        return 0
    return number


def only_addressed(value: Value) -> bool:
    """Whether a pointer and its constant-offset descendants only address memory.

    A derived pointer such as p + 32 needs no register either when its only
    uses are addresses. Follow those edges too, retaining pointers passed as
    data or used by variable-offset computations. Bound the walk because a
    shared address graph can otherwise be visited for every memory access.
    """
    pending = [value]
    visited: set[Value] = set()
    while pending:
        pointer = pending.pop()
        if pointer in visited:
            continue
        if len(visited) >= 64:
            return False
        visited.add(pointer)
        for use in pointer.uses:
            if not isinstance(use, OpOperand):
                return False
            user = use.owner
            if user.name is generic_ops.I_Load and use.number == 0:
                continue
            if user.name is generic_ops.I_Store and use.number == 1:
                continue
            if call_address_operand(user) == use.number:
                continue
            if (
                user.name is I_PtrAdd
                and use.number == 0
                and g.int_constant(user.operands[1].value) is not None
            ):
                pending.append(g.result_value(user))
                continue
            return False
    return True
