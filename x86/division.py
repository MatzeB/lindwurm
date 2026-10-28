"""Unsigned division with a guarded narrow path and the native DIV contract.

Selection proves the divisor fits unsigned 32 bits. Only the dividend needs
an upper-half test. Both paths return full-width RAX/RDX values, because a
32-bit DIV zeroes their upper halves. RDX is an explicit zero input, excluding
its use for a live divisor while the pseudo uses it for the width test.
"""

from __future__ import annotations

from mir.mioperation import (
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from x86.gen.registers import CLS_GR64, R_EFLAGS, R_RAX, R_RDX

I_DIV64r_FAST32 = mioperation_name(
    "DIV64r_FAST32",
    "movq\t%rax, %rdx\n\tshrq\t$32, %rdx\n\tjnz\t1f\n\t"
    "xorl\t%edx, %edx\n\tdivl\t$divisor32\n\tjmp\t2f\n"
    "1:\n\txorl\t%edx, %edx\n\tdivq\t$src1\n2:",
    MIOperationProperties,
    (),
    namespace="x86",
    text_name="DIV64r_FAST32",
    OP_state=ReadState(None, 0),
    OP_RAX=ReadRegister(None, 1, R_RAX),
    OP_RDX=ReadRegister(None, 2, R_RDX),
    OP_src1=ReadRegister("src1", 3, CLS_GR64),
    RES_state=WriteState(None, 0),
    RES_RAX=WriteRegister(None, 1, R_RAX),
    RES_RDX=WriteRegister(None, 2, R_RDX),
    RES_EFLAGS=WriteRegister(None, 3, R_EFLAGS),
)
