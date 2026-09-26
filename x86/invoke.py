"""Calls that may throw, as terminators of their block.

An LLVM `invoke` continues at its normal destination when the callee returns
and lands in a landing pad when it throws. The MIR form is the call itself as
terminator with the `INVOKE` control-flow shape: `outs[0]` is the normal
successor, `outs[1]` the landing pad (see `ControlFlowShape.INVOKE`). Making
the call the terminator is what puts every edge copy in front of the call, so
that nothing the landing pad relies on is left to instructions that run only
when the call returns.

Each opcode here is the matching call opcode with the terminator trait and
the shape added; operands, results, clobbers and assembly are the call's.
"""

from __future__ import annotations

from ir.ir import TERMINATOR
from mir.mioperation import (
    MI_OPERATION,
    ControlFlowShape,
    MIOperationName,
    mioperation_name,
)

from .gen.instructions import I_CALL64m, I_CALL64pcrel32, I_CALL64r


def _invoke(call: MIOperationName) -> MIOperationName:
    specs = {
        key: value
        for key, value in call.__dict__.items()
        if key.startswith(("OP_", "RES_"))
    }
    traits = tuple(trait for trait in call.traits if trait is not MI_OPERATION)
    return mioperation_name(
        f"INVOKE_{call.name}",
        call.asmstring,
        call.properties_type,
        (*traits, TERMINATOR),
        control_flow=ControlFlowShape.INVOKE,
        **specs,
    )


I_INVOKE_CALL64pcrel32 = _invoke(I_CALL64pcrel32)
I_INVOKE_CALL64m = _invoke(I_CALL64m)
I_INVOKE_CALL64r = _invoke(I_CALL64r)

# The invoke opcode of each call opcode.
INVOKES = {
    I_CALL64pcrel32: I_INVOKE_CALL64pcrel32,
    I_CALL64m: I_INVOKE_CALL64m,
    I_CALL64r: I_INVOKE_CALL64r,
}
