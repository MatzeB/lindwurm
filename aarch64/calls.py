"""Register arguments, clobbers and symbol references of BL and BLR."""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import TERMINATOR, OperationName
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    ControlFlowShape,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from mir.symbol import SymbolName
from mir.traits import NO_CODE

from .gen import registers as r

# BL and BLR may clobber all volatile GPRs. LR has an explicit definition.
_CLOBBERS = r.R_NZCV.register_units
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
BL = mioperation_name(
    "BL",
    "bl",
    CallProperties,
    (IS_CALL, MI_CLOBBERS),
    namespace="aarch64",
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
    RES_LR=WriteRegister(None, 1, r.R_LR),
)
BLR = mioperation_name(
    "BLR",
    "blr",
    CallProperties,
    (IS_CALL, MI_CLOBBERS),
    namespace="aarch64",
    OP_state=ReadState(None, 0),
    OP_Rn=ReadRegister("Rn", 1, r.CLS_GPR64),
    RES_state=WriteState(None, 0),
    RES_LR=WriteRegister(None, 1, r.R_LR),
)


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
