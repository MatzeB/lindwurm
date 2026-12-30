"""Thread pointer and TLS addresses. Keep linker-relaxable sequences intact."""

from __future__ import annotations

from llvm_ir.calling_convention import CXX_FAST_TLS
from mir.mifunction import MIFunction
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
    mioperation_name,
)
from passes.refusal import RefusedInputError

from .gen import registers as r
from .gen.instructions import ADRPProperties
from .operands import PageOperand

THREAD_POINTER = mioperation_name(
    "THREAD_POINTER",
    None,
    MIOperationProperties,
    (),
    namespace="aarch64",
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
)
TLS_LE = mioperation_name(
    "TLS_LE",
    None,
    ADRPProperties,
    (),
    namespace="aarch64",
    OP_label=PageOperand("label"),
    OP_Rn=ReadRegister("Rn", 0, r.CLS_GPR64),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
)
TLS_IE = mioperation_name(
    "TLS_IE",
    None,
    ADRPProperties,
    (),
    namespace="aarch64",
    OP_label=PageOperand("label"),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
)


class DescriptorProperties(ADRPProperties):
    __slots__ = ()

    @property
    def clobbers(self) -> int:
        # The stub saves X1 but the LDR before the call overwrites it.
        return r.R_NZCV.register_units | r.R_X0.register_units | r.R_X1.register_units


class TLVProperties(ADRPProperties):
    __slots__ = ()

    @property
    def clobbers(self) -> int:
        return (
            r.R_NZCV.register_units
            | r.R_X0.register_units
            | r.R_X16.register_units
            | r.R_X17.register_units
        )


TLSDESC_CALLSEQ = mioperation_name(
    "TLSDESC_CALLSEQ",
    None,
    DescriptorProperties,
    (IS_CALL, MI_CLOBBERS),
    namespace="aarch64",
    OP_label=PageOperand("label"),
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
    RES_LR=WriteRegister(None, 1, r.R_LR),
    RES_X0=WriteRegister(None, 2, r.R_X0),
)
TLV_CALL = mioperation_name(
    "TLV_CALL",
    None,
    TLVProperties,
    (IS_CALL, MI_CLOBBERS),
    namespace="aarch64",
    OP_label=PageOperand("label"),
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
    RES_LR=WriteRegister(None, 1, r.R_LR),
    RES_X0=WriteRegister(None, 2, r.R_X0),
)


def fast_tls(function: MIFunction) -> bool:
    decl = function.declaration
    return decl is not None and decl.calling_convention == CXX_FAST_TLS


def check_tls_calls(function: MIFunction) -> None:
    """Check selected calls and repeat at emission for late helpers."""
    if fast_tls(function):
        for block in function.blocks:
            for op in block:
                if op.has_trait(IS_CALL) and op.name is not TLV_CALL:
                    raise RefusedInputError(
                        f"@{function.name}: unsupported call in cxx_fast_tlscc "
                        "(dynamic initializer of a thread_local)"
                    )
