"""x86 preparation operations with explicit generic MIR operands.

These retain scalar floating-point types until selection. FloatNeg/FloatAbs
carry their bit mask as operand 1. FPToUI64 carries its 2**63 threshold there.
All three are pure; their constants pass through ordinary legalization.
"""

from __future__ import annotations

from ir.ir import OperationName

I_FloatNeg = OperationName("I_X86FloatNeg")
I_FloatAbs = OperationName("I_X86FloatAbs")
I_FPToUI64 = OperationName("I_X86FPToUI64")
