"""Choose the instruction and input registers of an unshifted integer copy."""

from __future__ import annotations

from mir.mioperation import MIOperationName
from mir.registers import Register

from .gen import registers as r
from .gen.instructions import I_ADDWri, I_ADDXri, I_ORRWrs, I_ORRXrs


def copy_form(
    dst: Register, src: Register
) -> tuple[MIOperationName, tuple[Register, ...]]:
    """ORR with zero, or ADD #0 when register 31 must mean SP throughout."""
    if dst in r.CLS_GPR64 and src in r.CLS_GPR64:
        return I_ORRXrs, (r.R_XZR, src)
    if dst in r.CLS_GPR32 and src in r.CLS_GPR32:
        return I_ORRWrs, (r.R_WZR, src)
    if dst in r.CLS_GPR64sp and src in r.CLS_GPR64sp:
        return I_ADDXri, (src,)
    if dst in r.CLS_GPR32sp and src in r.CLS_GPR32sp:
        return I_ADDWri, (src,)
    raise ValueError(f"cannot copy {src.name} to {dst.name} in one instruction")
