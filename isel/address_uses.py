"""Recognize pointers whose constant-offset descendants only address memory."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import BuiltinCallProperties
from isel.masked_memory import masked_address_operand

# The intrinsics with an argument that their instruction takes as its memory
# operand, and its number: the prefetch, and the cache-line, MXCSR and system
# operations of x86 (x86/isel/_isel_cache_state.py, x86/isel/_isel_system.py).
_ADDRESSING_INTRINSICS = {
    "llvm.prefetch.p0": 0,
    "llvm.x86.sse2.clflush": 0,
    "llvm.x86.clflushopt": 0,
    "llvm.x86.clwb": 0,
    "llvm.x86.cldemote": 0,
    "llvm.x86.prefetchrs": 0,
    "llvm.x86.sse.ldmxcsr": 0,
    "llvm.x86.sse.stmxcsr": 0,
    "llvm.x86.fxsave": 0,
    "llvm.x86.fxsave64": 0,
    "llvm.x86.fxrstor": 0,
    "llvm.x86.fxrstor64": 0,
    "llvm.x86.xsave": 0,
    "llvm.x86.xsave64": 0,
    "llvm.x86.xsavec": 0,
    "llvm.x86.xsavec64": 0,
    "llvm.x86.xsaveopt": 0,
    "llvm.x86.xsaveopt64": 0,
    "llvm.x86.xsaves": 0,
    "llvm.x86.xsaves64": 0,
    "llvm.x86.xrstor": 0,
    "llvm.x86.xrstor64": 0,
    "llvm.x86.xrstors": 0,
    "llvm.x86.xrstors64": 0,
    "llvm.x86.invpcid": 1,
    "llvm.x86.rstorssp": 0,
    "llvm.x86.clrssbsy": 0,
    "llvm.x86.wrssd": 1,
    "llvm.x86.wrssq": 1,
    "llvm.x86.wrussd": 1,
    "llvm.x86.wrussq": 1,
    "llvm.x86.directstore32": 0,
    "llvm.x86.directstore64": 0,
    "llvm.x86.movdir64b": 1,
    "llvm.x86.enqcmd": 1,
    "llvm.x86.enqcmds": 1,
    "llvm.x86.movrsqi": 0,
    "llvm.x86.movrshi": 0,
    "llvm.x86.movrssi": 0,
    "llvm.x86.movrsdi": 0,
    "llvm.x86.aadd32": 0,
    "llvm.x86.aadd64": 0,
    "llvm.x86.aand32": 0,
    "llvm.x86.aand64": 0,
    "llvm.x86.aor32": 0,
    "llvm.x86.aor64": 0,
    "llvm.x86.axor32": 0,
    "llvm.x86.axor64": 0,
    "llvm.x86.cmpccxadd32": 0,
    "llvm.x86.cmpccxadd64": 0,
}


def call_address_operand(operation: Operation) -> int | None:
    """The operand number of the address that an intrinsic call accesses in
    its address mode, as a load does: a masked load or store, a prefetch, a
    cache-line flush. None for anything else."""
    number = masked_address_operand(operation)
    if number is None and operation.name is generic_ops.I_BuiltinCall:
        name = operation.props(BuiltinCallProperties).callee_name
        return _ADDRESSING_INTRINSICS.get(name)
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
