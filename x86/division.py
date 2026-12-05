"""64-bit divisions with a guarded 32-bit path and the native DIV contract.

A 64-bit divide takes several times as long as a 32-bit one on most x86
cores. Each pseudo here tests at run time whether the operands fit 32 bits
and divides with DIV32 if they do, with the full-width divide otherwise:

- `I_DIV64r_FAST32`: unsigned, the divisor proven to fit; only the
  dividend's upper half is tested.
- `I_DIV64r_GUARDED`: unsigned, neither operand known to fit; the upper
  half of both is tested.
- `I_DIV64r_SHORT_DIVIDEND`: unsigned, the dividend proven to fit. A
  divisor above the dividend gives quotient 0 and the dividend as
  remainder without a divide; otherwise the divisor is at most the
  dividend and fits as well.
- `I_IDIV64r_GUARDED`: signed; operands that fit 32 bits unsigned are both
  non-negative, so DIV32 gives the signed quotient and remainder.
  Otherwise CQO and IDIV64, which keep the overflow trap.

All paths return full-width RAX/RDX values, because a 32-bit DIV zeroes
their upper halves. The width tests write RDX before reading the divisor,
so those pseudos declare an early-clobber result there. Only the short
dividend form reads an incoming RDX, which supplies zero to its DIV32.

For example, `I_DIV64r_GUARDED` with the divisor in RCX emits
`movq %rax, %rdx; orq %rcx, %rdx; shrq $32, %rdx; jnz 1f; divl %ecx;
jmp 2f; 1: xorl %edx, %edx; divq %rcx; 2:`.
"""

from __future__ import annotations

from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from x86.gen.registers import CLS_GR64, R_EFLAGS, R_RAX, R_RDX


def _guarded_division(
    name: str, asmstring: str, *, reads_high: bool = False
) -> MIOperationName:
    high_input = {"OP_RDX": ReadRegister(None, 2, R_RDX)} if reads_high else {}
    return mioperation_name(
        name,
        asmstring,
        MIOperationProperties,
        (),
        namespace="x86",
        text_name=name,
        OP_state=ReadState(None, 0),
        OP_RAX=ReadRegister(None, 1, R_RAX),
        **high_input,
        OP_src1=ReadRegister("src1", 3 if reads_high else 2, CLS_GR64),
        RES_state=WriteState(None, 0),
        RES_RAX=WriteRegister(None, 1, R_RAX),
        RES_RDX=WriteRegister(None, 2, R_RDX, early_clobber=not reads_high),
        RES_EFLAGS=WriteRegister(None, 3, R_EFLAGS),
    )


I_DIV64r_FAST32 = _guarded_division(
    "DIV64r_FAST32",
    "movq\t%rax, %rdx\n\tshrq\t$32, %rdx\n\tjnz\t1f\n\t"
    "xorl\t%edx, %edx\n\tdivl\t$divisor32\n\tjmp\t2f\n"
    "1:\n\txorl\t%edx, %edx\n\tdivq\t$src1\n2:",
)
# The width test leaves RDX zero on the narrow path.
I_DIV64r_GUARDED = _guarded_division(
    "DIV64r_GUARDED",
    "movq\t%rax, %rdx\n\torq\t$src1, %rdx\n\tshrq\t$32, %rdx\n\tjnz\t1f\n\t"
    "divl\t$divisor32\n\tjmp\t2f\n"
    "1:\n\txorl\t%edx, %edx\n\tdivq\t$src1\n2:",
)
# The narrow divide needs RDX's incoming zero.
I_DIV64r_SHORT_DIVIDEND = _guarded_division(
    "DIV64r_SHORT_DIVIDEND",
    "cmpq\t$src1, %rax\n\tjb\t1f\n\tdivl\t$divisor32\n\tjmp\t2f\n"
    "1:\n\tmovl\t%eax, %edx\n\txorl\t%eax, %eax\n2:",
    reads_high=True,
)
I_IDIV64r_GUARDED = _guarded_division(
    "IDIV64r_GUARDED",
    "movq\t%rax, %rdx\n\torq\t$src1, %rdx\n\tshrq\t$32, %rdx\n\tjnz\t1f\n\t"
    "divl\t$divisor32\n\tjmp\t2f\n"
    "1:\n\tcqto\n\tidivq\t$src1\n2:",
)

GUARDED_DIVISIONS = (
    I_DIV64r_FAST32,
    I_DIV64r_GUARDED,
    I_DIV64r_SHORT_DIVIDEND,
    I_IDIV64r_GUARDED,
)
