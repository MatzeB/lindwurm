"""Clobbering registers and being a call are separate traits."""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Operation
from mir.mioperation import IS_CALL, MI_CLOBBERS, clobbered_register_units
from x86.gen import instructions as insn
from x86.gen.registers import R_RAX, R_RCX
from x86.inline_asm import I_INLINEASM, InlineAsmProperties


def test_calls_clobber_and_call() -> None:
    for op in (
        insn.I_CALL64pcrel32,
        insn.I_CALL64r,
        insn.I_CALL64m,
        insn.I_CALL64pcrel32_INVOKE,
        insn.I_TLS_addr64,
        insn.I_TLS_desc64,
    ):
        assert op.has_trait(MI_CLOBBERS) and op.has_trait(IS_CALL), op


def test_inline_asm_clobbers_without_calling() -> None:
    assert I_INLINEASM.has_trait(MI_CLOBBERS)
    assert not I_INLINEASM.has_trait(IS_CALL)
    clobbers = R_RAX.register_units | R_RCX.register_units
    operation = Operation(
        I_INLINEASM, INVALID_BLOCK, InlineAsmProperties(clobbers=clobbers)
    )
    assert clobbered_register_units(operation) == clobbers


def test_jumps_neither_clobber_nor_call() -> None:
    assert not insn.I_TAILJMPd64.has_trait(IS_CALL)
    assert not insn.I_JMP_1.has_trait(MI_CLOBBERS)
