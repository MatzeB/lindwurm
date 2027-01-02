"""Register arguments, clobbers and symbol references of BL and BLR,
including their terminating forms with an abnormal successor, and of the
tail jumps TCRETURNdi and TCRETURNri."""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import TERMINATOR, OperationName
from mir.mifunction import MIFunction
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ControlFlowShape,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from mir.registers import assigned_register
from mir.symbol import SymbolName
from mir.traits import NO_CODE

from .gen import registers as r
from .operands import ImmediateOperand

# BL and BLR may clobber all volatile GPRs. LR has an explicit definition.
# Both ordinary calling conventions preserve only the low units of V8-V15.
SAVED_D = r.D_REGISTERS[8:16]
_CLOBBERS = r.R_NZCV.register_units | r.FP_UNITS
for _reg in SAVED_D:
    _CLOBBERS &= ~_reg.register_units
for _reg in (
    r.R_X0,
    r.R_X1,
    r.R_X2,
    r.R_X3,
    r.R_X4,
    r.R_X5,
    r.R_X6,
    r.R_X7,
    r.R_X8,
    r.R_X9,
    r.R_X10,
    r.R_X11,
    r.R_X12,
    r.R_X13,
    r.R_X14,
    r.R_X15,
    r.R_X16,
    r.R_X17,
    r.R_X18,
):
    _CLOBBERS |= _reg.register_units


@dataclass(slots=True, unsafe_hash=True)
class CallProperties(MIOperationProperties):
    symbol: SymbolName | None = None
    private: bool = False

    @property
    def clobbers(self) -> int:
        return _CLOBBERS

    def symbol_references(self, _kind: OperationName) -> tuple[SymbolName, ...]:
        return (self.symbol,) if self.symbol is not None else ()


# Fixed arguments and a possible X0 result follow the opcode operands.
def _call_opcode(indirect: bool, invoke: bool) -> MIOperationName:
    name = "BLR" if indirect else "BL"
    target = {"OP_Rn": ReadRegister("Rn", 1, r.CLS_GPR64)} if indirect else {}
    return mioperation_name(
        name + "_INVOKE" if invoke else name,
        name.lower(),
        CallProperties,
        (IS_CALL, MI_CLOBBERS, TERMINATOR) if invoke else (IS_CALL, MI_CLOBBERS),
        control_flow=ControlFlowShape.INVOKE if invoke else ControlFlowShape.NONE,
        namespace="aarch64",
        OP_state=ReadState(None, 0),
        **target,
        RES_state=WriteState(None, 0),
        RES_LR=WriteRegister(None, 1, r.R_LR),
    )


BL = _call_opcode(indirect=False, invoke=False)
BLR = _call_opcode(indirect=True, invoke=False)
BL_INVOKE = _call_opcode(indirect=False, invoke=True)
BLR_INVOKE = _call_opcode(indirect=True, invoke=True)


# A sibling call: B or BR after the epilogue, which returns where RET
# would. Like RET it reads LR, which the callee returns to, and the exit
# edge carries the state and the callee-saved registers; the arguments
# follow as fixed registers. Nothing of the function runs after it, so it
# neither clobbers nor counts as a call (aarch64/isel/tail_calls.py).
def _tail_opcode(indirect: bool) -> MIOperationName:
    target = {"OP_Rn": ReadRegister("Rn", 1, r.CLS_tcGPR64)} if indirect else {}
    return mioperation_name(
        "TCRETURNri" if indirect else "TCRETURNdi",
        "br" if indirect else "b",
        CallProperties,
        (TERMINATOR,),
        control_flow=ControlFlowShape.EXIT,
        namespace="aarch64",
        OP_LR=ReadRegister("LR", 0, r.CLS_GPR64),
        **target,
    )


TCRETURNdi = _tail_opcode(indirect=False)
TCRETURNri = _tail_opcode(indirect=True)
TAIL_JUMPS = (TCRETURNdi, TCRETURNri)


UNREACHABLE = mioperation_name(
    "UNREACHABLE",
    None,
    MIOperationProperties,
    (TERMINATOR, NO_CODE),
    namespace="aarch64",
    control_flow=ControlFlowShape.NORETURN,
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)


@dataclass(slots=True, unsafe_hash=True)
class BreakProperties(MIOperationProperties):
    imm: int


# llvm.trap, llvm.debugtrap and llvm.ubsantrap, with LLVM's immediates.
# It keeps its place in the state chain: a debug trap falls through, and
# the stores before it must be done.
BRK = mioperation_name(
    "BRK",
    "brk",
    BreakProperties,
    (),
    namespace="aarch64",
    OP_imm=ImmediateOperand("imm", 16),
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)
# llvm.get.rounding reads FPCR. It follows the state chain, as a read of
# the environment that fesetround and the like change.
READ_FPCR = mioperation_name(
    "read_fpcr",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    OP_state=ReadState(None, 0),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
    RES_state=WriteState(None, 1),
)
TRAP = mioperation_name(
    "TRAP",
    "brk",
    MIOperationProperties,
    (TERMINATOR,),
    namespace="aarch64",
    control_flow=ControlFlowShape.NORETURN,
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)


def uses_fp(function: MIFunction) -> bool:
    """The ABI includes D8 in the preserved values for FP users only."""
    return any(
        assigned_register(v) is r.R_D8 for v in reversed(function.exit().arguments)
    )
