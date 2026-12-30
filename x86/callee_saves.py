"""What the walk of regalloc/callee_saves.py needs to know of x86.

x86 saves the caller's values of RBP, R15 to R12 and RBX with pushes and
restores them with pops (x86/prologue_epilogue.py): `X86_CALLEE_SAVE_HOOKS`
names the registers in that order, and the 64-bit copies, spills and reloads
that move their values. The design is in doc/x86_isel.md, "Pushing
callee-saved registers".
"""

from __future__ import annotations

from ir.ir import Operation, Value
from mir.mioperation import RegisterClassResult
from mir.registers import assigned_register
from regalloc.callee_saves import CalleeSaveHooks

from .combine import operand_value, result
from .gen.instructions import I_MOV64mr, I_MOV64rm, I_MOV64rr
from .gen.registers import CLS_GR64, R_R12, R_R13, R_R14, R_R15, R_RBP, R_RBX

# LLVM's order, so that the prologues of both compilers read alike.
PUSH_ORDER = (R_RBP, R_R15, R_R14, R_R13, R_R12, R_RBX)


def _whole_register(value: Value) -> bool:
    """Whether `value` occupies a full 64-bit general purpose register, so that
    it can hold the caller's value of one."""
    constraint = value.type
    if isinstance(constraint, RegisterClassResult) and (
        constraint.subregister_index is not None
    ):
        return False
    return assigned_register(value) in CLS_GR64


def _copy_source(operation: Operation) -> Value | None:
    if operation.name is I_MOV64rr:
        return operation.operands[0].value
    return None


def _stored_value(store: Operation) -> Value:
    return operand_value(store, I_MOV64mr.OP_src)


def _reloaded_value(load: Operation) -> Value:
    return result(load, I_MOV64rm.RES_dst)


X86_CALLEE_SAVE_HOOKS = CalleeSaveHooks(
    order=PUSH_ORDER,
    whole_register=_whole_register,
    copy_source=_copy_source,
    stored_value=_stored_value,
    reloaded_value=_reloaded_value,
)
