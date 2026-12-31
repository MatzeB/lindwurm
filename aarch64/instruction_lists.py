"""AArch64 instruction lists, sets and maps, each with what it says.

LLVM's operand tables say what an instruction reads and writes; what passes
need beyond that — which transfer has which width and addressing forms,
which forms pair or write their base back, which instructions are pure,
which set flags — is collected here, as LLVM keeps it in AArch64InstrInfo.
Where one list is part of another, it is derived from it. Maps from generic
operations to instructions are selection rules and stay with the selection
(aarch64/isel/).

## Transfers

`Forms` names the four addressing forms of an integer transfer: base plus
scaled unsigned immediate, base plus unscaled signed byte displacement,
base plus W or X index. `LOADS` and `STORES` hold them by width in bits,
`SIGNED_LOADS` by width in memory and in the register, `FLOAT_LOADS` and
`FLOAT_STORES` those of S and D registers by width. `WRITEBACK_FORMS`
maps each base-plus-immediate single and pair to its pre- and post-indexed
form, `POST_INDEXED` collects the latter. `INDEX_SHIFT` gives the shift
assembly prints for a register-indexed form scaled by its width.

`PAIRED` maps a single to the pair that joins two of them, with its
direction and byte width (aarch64/pairs.py); `PLAIN_ACCESS_BYTES` gives the
bytes of the plain base-plus-immediate accesses a pair may be formed
across, and `UNORDERED_LOADS` the loads without ordering in every
addressing form. `OFFSET_FORMS` gives frame lowering the alternatives
for the same access with a different byte displacement, scaled first.

## Frame

`FRAME_PUSHES` and `FRAME_POPS` are the write-back forms the prologue and
epilogue move SP with; `FRAME_STORES` gives the bytes of each store that
can write a save slot, `WHOLE_STORES`, `WHOLE_LOADS` and `WHOLE_PAIRS` the
transfers of whole X registers that copy a register to a slot or back
(aarch64/unwind.py).

## Others

`DIVISIONS` and `PURE` (no mutable memory, calls or implicit flags) for placement
and CSE; `FLAG_SETTING_FORMS` maps an instruction to its form that also
sets NZCV; `BIT_TESTS` and `REGISTER_CONDITIONS` are the branches on a
register, with the condition (EQ or NE) each tests. TLS_LENGTHS gives
the emitted instruction counts for branch relaxation.
"""

from __future__ import annotations

import re
from collections.abc import Mapping
from dataclasses import dataclass

from ir.frozendict_compat import frozendict
from ir.ir import OperationName
from mir.mioperation import MIOperationName

from .gen import instructions
from .gen import registers as r
from .gen.instructions import (
    I_ADRP,
    I_CBNZW,
    I_CBNZX,
    I_CBZW,
    I_CBZX,
    I_TBNZW,
    I_TBNZX,
    I_TBZW,
    I_TBZX,
    I_ABSv1i64,
    I_ABSv2i32,
    I_ABSv2i64,
    I_ABSv4i16,
    I_ABSv4i32,
    I_ABSv8i8,
    I_ABSv8i16,
    I_ABSv16i8,
    I_ADDPv2i32,
    I_ADDPv2i64p,
    I_ADDPv16i8,
    I_ADDSWri,
    I_ADDSWrs,
    I_ADDSWrx,
    I_ADDSXri,
    I_ADDSXrs,
    I_ADDSXrx,
    I_ADDv1i64,
    I_ADDv2i32,
    I_ADDv2i64,
    I_ADDv4i16,
    I_ADDv4i32,
    I_ADDv8i8,
    I_ADDv8i16,
    I_ADDv16i8,
    I_ADDVv4i16v,
    I_ADDVv4i32v,
    I_ADDVv8i8v,
    I_ADDVv8i16v,
    I_ADDVv16i8v,
    I_ADDWri,
    I_ADDWrs,
    I_ADDWrx,
    I_ADDXri,
    I_ADDXrs,
    I_ADDXrx,
    I_ANDSWri,
    I_ANDSWrs,
    I_ANDSXri,
    I_ANDSXrs,
    I_ANDv8i8,
    I_ANDv16i8,
    I_ANDWri,
    I_ANDWrs,
    I_ANDXri,
    I_ANDXrs,
    I_ASRVWr,
    I_ASRVXr,
    I_BICWrs,
    I_BICXrs,
    I_BIFv8i8,
    I_BIFv16i8,
    I_BITv8i8,
    I_BITv16i8,
    I_BSLv8i8,
    I_BSLv16i8,
    I_CLZWr,
    I_CLZXr,
    I_CMEQv1i64,
    I_CMEQv2i32,
    I_CMEQv2i64,
    I_CMEQv4i16,
    I_CMEQv4i32,
    I_CMEQv8i8,
    I_CMEQv8i16,
    I_CMEQv16i8,
    I_CMGEv1i64,
    I_CMGEv2i32,
    I_CMGEv2i64,
    I_CMGEv4i16,
    I_CMGEv4i32,
    I_CMGEv8i8,
    I_CMGEv8i16,
    I_CMGEv16i8,
    I_CMGTv1i64,
    I_CMGTv2i32,
    I_CMGTv2i64,
    I_CMGTv4i16,
    I_CMGTv4i32,
    I_CMGTv8i8,
    I_CMGTv8i16,
    I_CMGTv16i8,
    I_CMHIv1i64,
    I_CMHIv2i32,
    I_CMHIv2i64,
    I_CMHIv4i16,
    I_CMHIv4i32,
    I_CMHIv8i8,
    I_CMHIv8i16,
    I_CMHIv16i8,
    I_CMHSv1i64,
    I_CMHSv2i32,
    I_CMHSv2i64,
    I_CMHSv4i16,
    I_CMHSv4i32,
    I_CMHSv8i8,
    I_CMHSv8i16,
    I_CMHSv16i8,
    I_CRC32Brr,
    I_CRC32CBrr,
    I_CRC32CHrr,
    I_CRC32CWrr,
    I_CRC32CXrr,
    I_CRC32Hrr,
    I_CRC32Wrr,
    I_CRC32Xrr,
    I_DUPi32,
    I_DUPi32_D,
    I_DUPi64,
    I_DUPv2i32gpr,
    I_DUPv2i32lane,
    I_DUPv2i32lane_D,
    I_DUPv2i64gpr,
    I_DUPv2i64lane,
    I_DUPv2i64lane_D,
    I_DUPv4i16gpr,
    I_DUPv4i16lane,
    I_DUPv4i16lane_D,
    I_DUPv4i32gpr,
    I_DUPv4i32lane,
    I_DUPv4i32lane_D,
    I_DUPv8i8gpr,
    I_DUPv8i8lane,
    I_DUPv8i8lane_D,
    I_DUPv8i16gpr,
    I_DUPv8i16lane,
    I_DUPv8i16lane_D,
    I_DUPv16i8gpr,
    I_DUPv16i8lane,
    I_DUPv16i8lane_D,
    I_EONWrs,
    I_EONXrs,
    I_EORv8i8,
    I_EORv16i8,
    I_EORWri,
    I_EORWrs,
    I_EORXri,
    I_EORXrs,
    I_EXTRWrri,
    I_EXTRXrri,
    I_EXTv8i8,
    I_EXTv16i8,
    I_FABSv2f32,
    I_FABSv2f64,
    I_FABSv4f32,
    I_FADDv2f32,
    I_FADDv2f64,
    I_FADDv4f32,
    I_FDIVv2f32,
    I_FDIVv2f64,
    I_FDIVv4f32,
    I_FMLAv2f32,
    I_FMLAv2f64,
    I_FMLAv4f32,
    I_FMLSv2f32,
    I_FMLSv2f64,
    I_FMLSv4f32,
    I_FMOVv2f32_ns,
    I_FMOVv2f64_ns,
    I_FMOVv4f32_ns,
    I_FMULv2f32,
    I_FMULv2f64,
    I_FMULv4f32,
    I_FNEGv2f32,
    I_FNEGv2f64,
    I_FNEGv4f32,
    I_FSQRTv2f32,
    I_FSQRTv2f64,
    I_FSQRTv4f32,
    I_FSUBv2f32,
    I_FSUBv2f64,
    I_FSUBv4f32,
    I_INSvi8gpr,
    I_INSvi8gpr_D,
    I_INSvi16gpr,
    I_INSvi16gpr_D,
    I_INSvi32gpr,
    I_INSvi32gpr_D,
    I_INSvi32lane,
    I_INSvi32lane_D,
    I_INSvi64gpr,
    I_INSvi64gpr_D,
    I_INSvi64lane,
    I_LDPDi,
    I_LDPDpost,
    I_LDPQi,
    I_LDPQpost,
    I_LDPQpre,
    I_LDPSWi,
    I_LDPSWpost,
    I_LDPSWpre,
    I_LDPWi,
    I_LDPWpost,
    I_LDPWpre,
    I_LDPXi,
    I_LDPXpost,
    I_LDPXpre,
    I_LDRBBpost,
    I_LDRBBpre,
    I_LDRBBroW,
    I_LDRBBroX,
    I_LDRBBui,
    I_LDRDpost,
    I_LDRHHpost,
    I_LDRHHpre,
    I_LDRHHroW,
    I_LDRHHroX,
    I_LDRHHui,
    I_LDRQpost,
    I_LDRQpre,
    I_LDRQroW,
    I_LDRQroX,
    I_LDRQui,
    I_LDRSBWpost,
    I_LDRSBWpre,
    I_LDRSBWroW,
    I_LDRSBWroX,
    I_LDRSBWui,
    I_LDRSBXpost,
    I_LDRSBXpre,
    I_LDRSBXroW,
    I_LDRSBXroX,
    I_LDRSBXui,
    I_LDRSHWpost,
    I_LDRSHWpre,
    I_LDRSHWroW,
    I_LDRSHWroX,
    I_LDRSHWui,
    I_LDRSHXpost,
    I_LDRSHXpre,
    I_LDRSHXroW,
    I_LDRSHXroX,
    I_LDRSHXui,
    I_LDRSWpost,
    I_LDRSWpre,
    I_LDRSWroW,
    I_LDRSWroX,
    I_LDRSWui,
    I_LDRWpost,
    I_LDRWpre,
    I_LDRWroW,
    I_LDRWroX,
    I_LDRWui,
    I_LDRXpost,
    I_LDRXpre,
    I_LDRXroW,
    I_LDRXroX,
    I_LDRXui,
    I_LDURBBi,
    I_LDURHHi,
    I_LDURQi,
    I_LDURSBWi,
    I_LDURSBXi,
    I_LDURSHWi,
    I_LDURSHXi,
    I_LDURSWi,
    I_LDURWi,
    I_LDURXi,
    I_LSLVWr,
    I_LSLVXr,
    I_LSRVWr,
    I_LSRVXr,
    I_MADDWrrr,
    I_MADDXrrr,
    I_MOVIv2d_ns,
    I_MOVIv2i32,
    I_MOVIv2s_msl,
    I_MOVIv4i16,
    I_MOVIv4i32,
    I_MOVIv4s_msl,
    I_MOVIv8b_ns,
    I_MOVIv8i16,
    I_MOVIv16b_ns,
    I_MOVKWi,
    I_MOVKXi,
    I_MOVNWi,
    I_MOVNXi,
    I_MOVZWi,
    I_MOVZXi,
    I_MSUBWrrr,
    I_MSUBXrrr,
    I_MULv2i32,
    I_MULv4i16,
    I_MULv4i32,
    I_MULv8i8,
    I_MULv8i16,
    I_MULv16i8,
    I_MVNIv2i32,
    I_MVNIv2s_msl,
    I_MVNIv4i16,
    I_MVNIv4i32,
    I_MVNIv4s_msl,
    I_MVNIv8i16,
    I_NEGv1i64,
    I_NEGv2i32,
    I_NEGv2i64,
    I_NEGv4i16,
    I_NEGv4i32,
    I_NEGv8i8,
    I_NEGv8i16,
    I_NEGv16i8,
    I_NOTv8i8,
    I_NOTv16i8,
    I_ORNWrs,
    I_ORNXrs,
    I_ORRv8i8,
    I_ORRv16i8,
    I_ORRWri,
    I_ORRWrs,
    I_ORRXri,
    I_ORRXrs,
    I_PRFMroW,
    I_PRFMroX,
    I_PRFMui,
    I_PRFUMi,
    I_RBITWr,
    I_RBITXr,
    I_REV16v8i8,
    I_REV16v16i8,
    I_REV16Wr,
    I_REV32v8i8,
    I_REV32v16i8,
    I_REV64v8i8,
    I_REV64v16i8,
    I_REVWr,
    I_REVXr,
    I_RORVWr,
    I_RORVXr,
    I_SBFMWri,
    I_SBFMXri,
    I_SDIVWr,
    I_SDIVXr,
    I_SHLv2i32_shift,
    I_SHLv2i64_shift,
    I_SHLv4i16_shift,
    I_SHLv4i32_shift,
    I_SHLv8i8_shift,
    I_SHLv8i16_shift,
    I_SHLv16i8_shift,
    I_SMADDLrrr,
    I_SMAXPv2i32,
    I_SMAXv2i32,
    I_SMAXv4i16,
    I_SMAXv4i32,
    I_SMAXv8i8,
    I_SMAXv8i16,
    I_SMAXv16i8,
    I_SMAXVv4i16v,
    I_SMAXVv4i32v,
    I_SMAXVv8i8v,
    I_SMAXVv8i16v,
    I_SMAXVv16i8v,
    I_SMINPv2i32,
    I_SMINv2i32,
    I_SMINv4i16,
    I_SMINv4i32,
    I_SMINv8i8,
    I_SMINv8i16,
    I_SMINv16i8,
    I_SMINVv4i16v,
    I_SMINVv4i32v,
    I_SMINVv8i8v,
    I_SMINVv8i16v,
    I_SMINVv16i8v,
    I_SMULHrr,
    I_SSHLLv2i32_shift,
    I_SSHLLv4i16_shift,
    I_SSHLLv4i32_shift,
    I_SSHLLv8i8_shift,
    I_SSHLLv8i16_shift,
    I_SSHLLv16i8_shift,
    I_SSHLv1i64,
    I_SSHLv2i32,
    I_SSHLv2i64,
    I_SSHLv4i16,
    I_SSHLv4i32,
    I_SSHLv8i8,
    I_SSHLv8i16,
    I_SSHLv16i8,
    I_SSHRv2i32_shift,
    I_SSHRv2i64_shift,
    I_SSHRv4i16_shift,
    I_SSHRv4i32_shift,
    I_SSHRv8i8_shift,
    I_SSHRv8i16_shift,
    I_SSHRv16i8_shift,
    I_STPDi,
    I_STPDpre,
    I_STPQi,
    I_STPQpost,
    I_STPQpre,
    I_STPWi,
    I_STPWpost,
    I_STPWpre,
    I_STPXi,
    I_STPXpost,
    I_STPXpre,
    I_STRBBpost,
    I_STRBBpre,
    I_STRBBroW,
    I_STRBBroX,
    I_STRBBui,
    I_STRDpre,
    I_STRHHpost,
    I_STRHHpre,
    I_STRHHroW,
    I_STRHHroX,
    I_STRHHui,
    I_STRQpost,
    I_STRQpre,
    I_STRQroW,
    I_STRQroX,
    I_STRQui,
    I_STRWpost,
    I_STRWpre,
    I_STRWroW,
    I_STRWroX,
    I_STRWui,
    I_STRXpost,
    I_STRXpre,
    I_STRXroW,
    I_STRXroX,
    I_STRXui,
    I_STURBBi,
    I_STURHHi,
    I_STURQi,
    I_STURWi,
    I_STURXi,
    I_SUBSWri,
    I_SUBSWrs,
    I_SUBSWrx,
    I_SUBSXri,
    I_SUBSXrs,
    I_SUBSXrx,
    I_SUBv1i64,
    I_SUBv2i32,
    I_SUBv2i64,
    I_SUBv4i16,
    I_SUBv4i32,
    I_SUBv8i8,
    I_SUBv8i16,
    I_SUBv16i8,
    I_SUBWri,
    I_SUBWrs,
    I_SUBWrx,
    I_SUBXri,
    I_SUBXrs,
    I_SUBXrx,
    I_TRN1v2i32,
    I_TRN1v2i64,
    I_TRN1v4i16,
    I_TRN1v4i32,
    I_TRN1v8i8,
    I_TRN1v8i16,
    I_TRN1v16i8,
    I_TRN2v2i32,
    I_TRN2v2i64,
    I_TRN2v4i16,
    I_TRN2v4i32,
    I_TRN2v8i8,
    I_TRN2v8i16,
    I_TRN2v16i8,
    I_UBFMWri,
    I_UBFMXri,
    I_UDIVWr,
    I_UDIVXr,
    I_UMADDLrrr,
    I_UMAXPv2i32,
    I_UMAXv2i32,
    I_UMAXv4i16,
    I_UMAXv4i32,
    I_UMAXv8i8,
    I_UMAXv8i16,
    I_UMAXv16i8,
    I_UMAXVv4i16v,
    I_UMAXVv4i32v,
    I_UMAXVv8i8v,
    I_UMAXVv8i16v,
    I_UMAXVv16i8v,
    I_UMINPv2i32,
    I_UMINv2i32,
    I_UMINv4i16,
    I_UMINv4i32,
    I_UMINv8i8,
    I_UMINv8i16,
    I_UMINv16i8,
    I_UMINVv4i16v,
    I_UMINVv4i32v,
    I_UMINVv8i8v,
    I_UMINVv8i16v,
    I_UMINVv16i8v,
    I_UMOVvi8,
    I_UMOVvi8_D,
    I_UMOVvi16,
    I_UMOVvi16_D,
    I_UMOVvi32,
    I_UMOVvi32_D,
    I_UMOVvi64,
    I_UMOVvi64_D,
    I_UMULHrr,
    I_USHLLv2i32_shift,
    I_USHLLv4i16_shift,
    I_USHLLv4i32_shift,
    I_USHLLv8i8_shift,
    I_USHLLv8i16_shift,
    I_USHLLv16i8_shift,
    I_USHLv1i64,
    I_USHLv2i32,
    I_USHLv2i64,
    I_USHLv4i16,
    I_USHLv4i32,
    I_USHLv8i8,
    I_USHLv8i16,
    I_USHLv16i8,
    I_USHRv2i32_shift,
    I_USHRv2i64_shift,
    I_USHRv4i16_shift,
    I_USHRv4i32_shift,
    I_USHRv8i8_shift,
    I_USHRv8i16_shift,
    I_USHRv16i8_shift,
    I_UZP1v2i32,
    I_UZP1v2i64,
    I_UZP1v4i16,
    I_UZP1v4i32,
    I_UZP1v8i8,
    I_UZP1v8i16,
    I_UZP1v16i8,
    I_UZP2v2i32,
    I_UZP2v2i64,
    I_UZP2v4i16,
    I_UZP2v4i32,
    I_UZP2v8i8,
    I_UZP2v8i16,
    I_UZP2v16i8,
    I_XTNv2i32,
    I_XTNv4i16,
    I_XTNv8i8,
    I_ZIP1v2i32,
    I_ZIP1v2i64,
    I_ZIP1v4i16,
    I_ZIP1v4i32,
    I_ZIP1v8i8,
    I_ZIP1v8i16,
    I_ZIP1v16i8,
    I_ZIP2v2i32,
    I_ZIP2v2i64,
    I_ZIP2v4i16,
    I_ZIP2v4i32,
    I_ZIP2v8i8,
    I_ZIP2v8i16,
    I_ZIP2v16i8,
)
from .inline_asm import INLINEASM, INLINEASM_BR
from .moves import MOVaddr, MOVi32imm, MOVi64imm
from .stack import (
    GUARD_DIRECT,
    GUARD_GOT,
    STACK_LOAD,
    STACK_LOAD_D,
    STACK_LOAD_Q,
    STACK_LOAD_S,
    STACK_STORE,
    STACK_STORE_D,
    STACK_STORE_Q,
    STACK_STORE_S,
)
from .thread_local import THREAD_POINTER, TLS_IE, TLS_LE, TLSDESC_CALLSEQ, TLV_CALL

INLINE_ASM = frozenset((INLINEASM, INLINEASM_BR))


@dataclass(frozen=True, slots=True)
class Forms:
    scaled: MIOperationName
    unscaled: MIOperationName
    word: MIOperationName
    double: MIOperationName


PREFETCH = Forms(I_PRFMui, I_PRFUMi, I_PRFMroW, I_PRFMroX)

LOADS: Mapping[int, Forms] = frozendict(
    {
        8: Forms(I_LDRBBui, I_LDURBBi, I_LDRBBroW, I_LDRBBroX),
        16: Forms(I_LDRHHui, I_LDURHHi, I_LDRHHroW, I_LDRHHroX),
        32: Forms(I_LDRWui, I_LDURWi, I_LDRWroW, I_LDRWroX),
        128: Forms(I_LDRQui, I_LDURQi, I_LDRQroW, I_LDRQroX),
        64: Forms(I_LDRXui, I_LDURXi, I_LDRXroW, I_LDRXroX),
    }
)
STORES: Mapping[int, Forms] = frozendict(
    {
        8: Forms(I_STRBBui, I_STURBBi, I_STRBBroW, I_STRBBroX),
        16: Forms(I_STRHHui, I_STURHHi, I_STRHHroW, I_STRHHroX),
        32: Forms(I_STRWui, I_STURWi, I_STRWroW, I_STRWroX),
        128: Forms(I_STRQui, I_STURQi, I_STRQroW, I_STRQroX),
        64: Forms(I_STRXui, I_STURXi, I_STRXroW, I_STRXroX),
    }
)
SIGNED_LOADS: Mapping[tuple[int, int], Forms] = frozendict(
    {
        (8, 32): Forms(I_LDRSBWui, I_LDURSBWi, I_LDRSBWroW, I_LDRSBWroX),
        (8, 64): Forms(I_LDRSBXui, I_LDURSBXi, I_LDRSBXroW, I_LDRSBXroX),
        (16, 32): Forms(I_LDRSHWui, I_LDURSHWi, I_LDRSHWroW, I_LDRSHWroX),
        (16, 64): Forms(I_LDRSHXui, I_LDURSHXi, I_LDRSHXroW, I_LDRSHXroX),
        (32, 64): Forms(I_LDRSWui, I_LDURSWi, I_LDRSWroW, I_LDRSWroX),
    }
)

_I = instructions
FLOAT_LOADS: Mapping[int, Forms] = frozendict(
    {
        16: Forms(_I.I_LDRHui, _I.I_LDURHi, _I.I_LDRHroW, _I.I_LDRHroX),
        32: Forms(_I.I_LDRSui, _I.I_LDURSi, _I.I_LDRSroW, _I.I_LDRSroX),
        64: Forms(_I.I_LDRDui, _I.I_LDURDi, _I.I_LDRDroW, _I.I_LDRDroX),
    }
)
FLOAT_STORES: Mapping[int, Forms] = frozendict(
    {
        16: Forms(_I.I_STRHui, _I.I_STURHi, _I.I_STRHroW, _I.I_STRHroX),
        32: Forms(_I.I_STRSui, _I.I_STURSi, _I.I_STRSroW, _I.I_STRSroX),
        64: Forms(_I.I_STRDui, _I.I_STURDi, _I.I_STRDroW, _I.I_STRDroX),
    }
)

# The scaled and unscaled base-plus-immediate forms share the same
# pre/post-indexed variants.
_SINGLE_WRITEBACK = (
    (LOADS[128], I_LDRQpre, I_LDRQpost),
    (STORES[128], I_STRQpre, I_STRQpost),
    (LOADS[8], I_LDRBBpre, I_LDRBBpost),
    (LOADS[16], I_LDRHHpre, I_LDRHHpost),
    (LOADS[32], I_LDRWpre, I_LDRWpost),
    (LOADS[64], I_LDRXpre, I_LDRXpost),
    (STORES[8], I_STRBBpre, I_STRBBpost),
    (STORES[16], I_STRHHpre, I_STRHHpost),
    (STORES[32], I_STRWpre, I_STRWpost),
    (STORES[64], I_STRXpre, I_STRXpost),
    (SIGNED_LOADS[8, 32], I_LDRSBWpre, I_LDRSBWpost),
    (SIGNED_LOADS[8, 64], I_LDRSBXpre, I_LDRSBXpost),
    (SIGNED_LOADS[16, 32], I_LDRSHWpre, I_LDRSHWpost),
    (SIGNED_LOADS[16, 64], I_LDRSHXpre, I_LDRSHXpost),
    (SIGNED_LOADS[32, 64], I_LDRSWpre, I_LDRSWpost),
    (FLOAT_LOADS[16], _I.I_LDRHpre, _I.I_LDRHpost),
    (FLOAT_LOADS[32], _I.I_LDRSpre, _I.I_LDRSpost),
    (FLOAT_LOADS[64], _I.I_LDRDpre, I_LDRDpost),
    (FLOAT_STORES[16], _I.I_STRHpre, _I.I_STRHpost),
    (FLOAT_STORES[32], _I.I_STRSpre, _I.I_STRSpost),
    (FLOAT_STORES[64], I_STRDpre, _I.I_STRDpost),
)
WRITEBACK_FORMS: Mapping[OperationName, tuple[MIOperationName, MIOperationName]] = (
    frozendict(
        {
            **{
                name: (pre, post)
                for forms, pre, post in _SINGLE_WRITEBACK
                for name in (forms.scaled, forms.unscaled)
            },
            I_LDPQi: (I_LDPQpre, I_LDPQpost),
            _I.I_LDPSi: (_I.I_LDPSpre, _I.I_LDPSpost),
            _I.I_STPSi: (_I.I_STPSpre, _I.I_STPSpost),
            I_LDPDi: (_I.I_LDPDpre, I_LDPDpost),
            I_STPDi: (I_STPDpre, _I.I_STPDpost),
            I_STPQi: (I_STPQpre, I_STPQpost),
            I_LDPXi: (I_LDPXpre, I_LDPXpost),
            I_STPXi: (I_STPXpre, I_STPXpost),
            I_LDPWi: (I_LDPWpre, I_LDPWpost),
            I_LDPSWi: (I_LDPSWpre, I_LDPSWpost),
            I_STPWi: (I_STPWpre, I_STPWpost),
        }
    )
)
POST_INDEXED = frozenset(post for _, post in WRITEBACK_FORMS.values()) | {
    I_LDPDpost,
    I_LDRDpost,
}

# Assembly prints the shift in bits, the instruction stores one scale bit.
INDEX_SHIFT: Mapping[OperationName, int] = frozendict(
    {
        name: bits.bit_length() - 4
        for bits, forms in (
            (64, PREFETCH),
            *LOADS.items(),
            *STORES.items(),
            *((k[0], v) for k, v in SIGNED_LOADS.items()),
            *FLOAT_LOADS.items(),
            *FLOAT_STORES.items(),
        )
        for name in (forms.word, forms.double)
    }
)

# Single transfer: direction, byte width in memory and matching pair.
PAIRED: Mapping[OperationName, tuple[bool, int, MIOperationName]] = frozendict(
    {
        **{
            name: (True, bits // 8, pair)
            for bits, pair in ((128, I_LDPQi), (64, I_LDPXi), (32, I_LDPWi))
            for name in (LOADS[bits].scaled, LOADS[bits].unscaled)
        },
        **{
            name: (True, bits // 8, pair)
            for bits, pair in ((64, I_LDPDi), (32, _I.I_LDPSi))
            for name in (FLOAT_LOADS[bits].scaled, FLOAT_LOADS[bits].unscaled)
        },
        **{
            name: (False, bits // 8, pair)
            for bits, pair in ((64, I_STPDi), (32, _I.I_STPSi))
            for name in (FLOAT_STORES[bits].scaled, FLOAT_STORES[bits].unscaled)
        },
        **dict.fromkeys(
            (SIGNED_LOADS[32, 64].scaled, SIGNED_LOADS[32, 64].unscaled),
            (True, 4, I_LDPSWi),
        ),
        **{
            name: (False, bits // 8, pair)
            for bits, pair in ((128, I_STPQi), (64, I_STPXi), (32, I_STPWi))
            for name in (STORES[bits].scaled, STORES[bits].unscaled)
        },
    }
)
OFFSET_FORMS: Mapping[OperationName, tuple[MIOperationName, ...]] = frozendict(
    {
        **{
            name: (forms.scaled, forms.unscaled)
            for forms, _, _ in _SINGLE_WRITEBACK
            for name in (forms.scaled, forms.unscaled)
        },
        **{pair: (pair,) for _, _, pair in PAIRED.values()},
    }
)
# Plain accesses whose address is a base and an immediate: what may lie
# between two paired ones when the base is the same and the bytes differ.
PLAIN_ACCESS_BYTES: Mapping[OperationName, int] = frozendict(
    {
        **{name: size for name, (_, size, _) in PAIRED.items()},
        **{
            name: 2
            for table in (FLOAT_LOADS, FLOAT_STORES)
            for name in (table[16].scaled, table[16].unscaled)
        },
        **{
            name: bits // 8
            for table in (LOADS, STORES)
            for bits in (16, 8)
            for name in (table[bits].scaled, table[bits].unscaled)
        },
        **{
            name: memory // 8
            for (memory, _), forms in SIGNED_LOADS.items()
            for name in (forms.scaled, forms.unscaled)
        },
        I_LDPQi: 32,
        I_STPQi: 32,
        I_LDPDi: 16,
        I_STPDi: 16,
        _I.I_LDPSi: 8,
        _I.I_STPSi: 8,
        I_LDPXi: 16,
        I_STPXi: 16,
        I_LDPWi: 8,
        I_LDPSWi: 8,
        I_STPWi: 8,
    }
)
# Loads without ordering of every addressing form: what may lie between
# two paired loads unless volatile or chained in state to one of them.
UNORDERED_LOADS = frozenset(
    name
    for name in vars(instructions).values()
    if isinstance(name, MIOperationName)
    and re.fullmatch(r"LD(R|UR|P)[A-Z]*(ui|i|roW|roX)", name.name)
)

STACK_LOADS = (STACK_LOAD, STACK_LOAD_S, STACK_LOAD_D, STACK_LOAD_Q)
STACK_STORES = (STACK_STORE, STACK_STORE_S, STACK_STORE_D, STACK_STORE_Q)
STACK_ACCESSES = frozenset((*STACK_LOADS, *STACK_STORES))

FP_COPIES = frozendict(
    {
        r.CLS_FPR32: instructions.I_FMOVSr,
        r.CLS_FPR64: instructions.I_FMOVDr,
        r.CLS_FPR128: instructions.I_ORRv16i8,
    }
)
FP_SPILLS = frozendict(
    {
        r.CLS_FPR32: (STACK_LOAD_S, STACK_STORE_S),
        r.CLS_FPR64: (STACK_LOAD_D, STACK_STORE_D),
        r.CLS_FPR128: (STACK_LOAD_Q, STACK_STORE_Q),
    }
)
FP_SLOT_BYTES = frozendict(
    {op: cls.size_bits // 8 for cls, ops in FP_SPILLS.items() for op in ops}
)
# Scaled and unscaled frame accesses by size in bytes.
FP_LOADS = frozendict(
    {
        4: (instructions.I_LDRSui, instructions.I_LDURSi),
        8: (instructions.I_LDRDui, instructions.I_LDURDi),
        16: (I_LDRQui, I_LDURQi),
    }
)
FP_STORES = frozendict(
    {
        4: (instructions.I_STRSui, instructions.I_STURSi),
        8: (instructions.I_STRDui, instructions.I_STURDi),
        16: (I_STRQui, I_STURQi),
    }
)

# Write-back forms the prologue and epilogue move SP with: the base moves
# by the offset, before the access (pre-indexed) or after it
# (post-indexed, which reads the base itself).
FRAME_PUSHES = (I_STPDpre, I_STRDpre, I_STPXpre, I_STRXpre)
FRAME_POPS = (I_LDPDpost, I_LDRDpost, I_LDPXpost, I_LDRXpost)
FRAME_WRITEBACK = (*FRAME_PUSHES, *FRAME_POPS)
# The bytes each store writes at its address. Stores with a register
# offset go into arrays and never reach a tracked slot. Atomic stores and
# read-modify-writes (STLR, STLUR, CAS, SWP, LDADD and the rest of LSE)
# with SP as base reach only locals, never a save slot, so like stores
# through any other pointer they write no tracked location.
FRAME_STORES: Mapping[OperationName, int] = frozendict(
    {
        **{name: width for width, names in FP_STORES.items() for name in names},
        I_STPXi: 16,
        I_STPWi: 8,
        I_STPQi: 32,
        I_STPDpre: 16,
        I_STRDpre: 8,
        I_STPDi: 16,
        I_STPXpre: 16,
        I_STRXpre: 8,
        **{
            name: bits // 8
            for bits in (64, 32, 16, 8)
            for name in (STORES[bits].scaled, STORES[bits].unscaled)
        },
    }
)
# Transfers of whole X registers, to a slot and back.
WHOLE_STORES = (
    *FP_STORES[8],
    I_STPDi,
    STORES[64].scaled,
    STORES[64].unscaled,
    I_STPXi,
    *FRAME_PUSHES,
)
WHOLE_LOADS = (
    *FP_LOADS[8],
    I_LDPDi,
    LOADS[64].scaled,
    LOADS[64].unscaled,
    I_LDPXi,
    *FRAME_POPS,
)
WHOLE_PAIRS = (
    I_STPDi,
    I_STPDpre,
    I_LDPDi,
    I_LDPDpost,
    I_STPXi,
    I_STPXpre,
    I_LDPXi,
    I_LDPXpost,
)

DIVISIONS = (I_SDIVWr, I_SDIVXr, I_UDIVWr, I_UDIVXr)
GUARD_LENGTHS: Mapping[OperationName, int] = frozendict({GUARD_DIRECT: 2, GUARD_GOT: 3})
TLS_LENGTHS: Mapping[OperationName, int] = frozendict(
    {THREAD_POINTER: 1, TLS_IE: 2, TLS_LE: 2, TLSDESC_CALLSEQ: 4, TLV_CALL: 4}
)

CRC32: Mapping[str, MIOperationName] = frozendict(
    {
        "llvm.aarch64.crc32b": I_CRC32Brr,
        "llvm.aarch64.crc32h": I_CRC32Hrr,
        "llvm.aarch64.crc32w": I_CRC32Wrr,
        "llvm.aarch64.crc32x": I_CRC32Xrr,
        "llvm.aarch64.crc32cb": I_CRC32CBrr,
        "llvm.aarch64.crc32ch": I_CRC32CHrr,
        "llvm.aarch64.crc32cw": I_CRC32CWrr,
        "llvm.aarch64.crc32cx": I_CRC32CXrr,
    }
)

REDUCTIONS = {
    ("add", 64, 8): I_ADDVv8i8v,
    ("add", 64, 16): I_ADDVv4i16v,
    ("add", 64, 32): I_ADDPv2i32,
    ("add", 128, 8): I_ADDVv16i8v,
    ("add", 128, 16): I_ADDVv8i16v,
    ("add", 128, 32): I_ADDVv4i32v,
    ("smin", 64, 8): I_SMINVv8i8v,
    ("smin", 64, 16): I_SMINVv4i16v,
    ("smin", 64, 32): I_SMINPv2i32,
    ("smin", 128, 8): I_SMINVv16i8v,
    ("smin", 128, 16): I_SMINVv8i16v,
    ("smin", 128, 32): I_SMINVv4i32v,
    ("smax", 64, 8): I_SMAXVv8i8v,
    ("smax", 64, 16): I_SMAXVv4i16v,
    ("smax", 64, 32): I_SMAXPv2i32,
    ("smax", 128, 8): I_SMAXVv16i8v,
    ("smax", 128, 16): I_SMAXVv8i16v,
    ("smax", 128, 32): I_SMAXVv4i32v,
    ("umin", 64, 8): I_UMINVv8i8v,
    ("umin", 64, 16): I_UMINVv4i16v,
    ("umin", 64, 32): I_UMINPv2i32,
    ("umin", 128, 8): I_UMINVv16i8v,
    ("umin", 128, 16): I_UMINVv8i16v,
    ("umin", 128, 32): I_UMINVv4i32v,
    ("umax", 64, 8): I_UMAXVv8i8v,
    ("umax", 64, 16): I_UMAXVv4i16v,
    ("umax", 64, 32): I_UMAXPv2i32,
    ("umax", 128, 8): I_UMAXVv16i8v,
    ("umax", 128, 16): I_UMAXVv8i16v,
    ("umax", 128, 32): I_UMAXVv4i32v,
    ("add", 128, 64): I_ADDPv2i64p,
}
REDUCTION_FORMS = {name: form for form, name in REDUCTIONS.items()}

# Bitwise instructions always use the byte arrangement.
VECTOR_ALU = {
    ("fadd", 64, 32): I_FADDv2f32,
    ("fadd", 128, 32): I_FADDv4f32,
    ("fadd", 128, 64): I_FADDv2f64,
    ("fsub", 64, 32): I_FSUBv2f32,
    ("fsub", 128, 32): I_FSUBv4f32,
    ("fsub", 128, 64): I_FSUBv2f64,
    ("fmul", 64, 32): I_FMULv2f32,
    ("fmul", 128, 32): I_FMULv4f32,
    ("fmul", 128, 64): I_FMULv2f64,
    ("fdiv", 64, 32): I_FDIVv2f32,
    ("fdiv", 128, 32): I_FDIVv4f32,
    ("fdiv", 128, 64): I_FDIVv2f64,
    ("fneg", 64, 32): I_FNEGv2f32,
    ("fneg", 128, 32): I_FNEGv4f32,
    ("fneg", 128, 64): I_FNEGv2f64,
    ("fabs", 64, 32): I_FABSv2f32,
    ("fabs", 128, 32): I_FABSv4f32,
    ("fabs", 128, 64): I_FABSv2f64,
    ("fsqrt", 64, 32): I_FSQRTv2f32,
    ("fsqrt", 128, 32): I_FSQRTv4f32,
    ("fsqrt", 128, 64): I_FSQRTv2f64,
    ("fmla", 64, 32): I_FMLAv2f32,
    ("fmla", 128, 32): I_FMLAv4f32,
    ("fmla", 128, 64): I_FMLAv2f64,
    ("fmls", 64, 32): I_FMLSv2f32,
    ("fmls", 128, 32): I_FMLSv4f32,
    ("fmls", 128, 64): I_FMLSv2f64,
    ("addp", 128, 8): I_ADDPv16i8,
    ("xtn", 64, 8): I_XTNv8i8,
    ("xtn", 64, 16): I_XTNv4i16,
    ("xtn", 64, 32): I_XTNv2i32,
    ("sshll", 64, 8): I_SSHLLv8i8_shift,
    ("sshll", 128, 8): I_SSHLLv16i8_shift,
    ("sshll", 64, 16): I_SSHLLv4i16_shift,
    ("sshll", 128, 16): I_SSHLLv8i16_shift,
    ("sshll", 64, 32): I_SSHLLv2i32_shift,
    ("sshll", 128, 32): I_SSHLLv4i32_shift,
    ("ushll", 64, 8): I_USHLLv8i8_shift,
    ("ushll", 128, 8): I_USHLLv16i8_shift,
    ("ushll", 64, 16): I_USHLLv4i16_shift,
    ("ushll", 128, 16): I_USHLLv8i16_shift,
    ("ushll", 64, 32): I_USHLLv2i32_shift,
    ("ushll", 128, 32): I_USHLLv4i32_shift,
    ("not", 64, 8): I_NOTv8i8,
    ("not", 128, 8): I_NOTv16i8,
    ("bsl", 64, 8): I_BSLv8i8,
    ("bsl", 128, 8): I_BSLv16i8,
    ("bif", 64, 8): I_BIFv8i8,
    ("bif", 128, 8): I_BIFv16i8,
    ("bit", 64, 8): I_BITv8i8,
    ("bit", 128, 8): I_BITv16i8,
    ("cmeq", 64, 8): I_CMEQv8i8,
    ("cmeq", 64, 16): I_CMEQv4i16,
    ("cmeq", 64, 32): I_CMEQv2i32,
    ("cmeq", 64, 64): I_CMEQv1i64,
    ("cmeq", 128, 8): I_CMEQv16i8,
    ("cmeq", 128, 16): I_CMEQv8i16,
    ("cmeq", 128, 32): I_CMEQv4i32,
    ("cmeq", 128, 64): I_CMEQv2i64,
    ("cmge", 64, 8): I_CMGEv8i8,
    ("cmge", 64, 16): I_CMGEv4i16,
    ("cmge", 64, 32): I_CMGEv2i32,
    ("cmge", 64, 64): I_CMGEv1i64,
    ("cmge", 128, 8): I_CMGEv16i8,
    ("cmge", 128, 16): I_CMGEv8i16,
    ("cmge", 128, 32): I_CMGEv4i32,
    ("cmge", 128, 64): I_CMGEv2i64,
    ("cmgt", 64, 8): I_CMGTv8i8,
    ("cmgt", 64, 16): I_CMGTv4i16,
    ("cmgt", 64, 32): I_CMGTv2i32,
    ("cmgt", 64, 64): I_CMGTv1i64,
    ("cmgt", 128, 8): I_CMGTv16i8,
    ("cmgt", 128, 16): I_CMGTv8i16,
    ("cmgt", 128, 32): I_CMGTv4i32,
    ("cmgt", 128, 64): I_CMGTv2i64,
    ("cmhs", 64, 8): I_CMHSv8i8,
    ("cmhs", 64, 16): I_CMHSv4i16,
    ("cmhs", 64, 32): I_CMHSv2i32,
    ("cmhs", 64, 64): I_CMHSv1i64,
    ("cmhs", 128, 8): I_CMHSv16i8,
    ("cmhs", 128, 16): I_CMHSv8i16,
    ("cmhs", 128, 32): I_CMHSv4i32,
    ("cmhs", 128, 64): I_CMHSv2i64,
    ("cmhi", 64, 8): I_CMHIv8i8,
    ("cmhi", 64, 16): I_CMHIv4i16,
    ("cmhi", 64, 32): I_CMHIv2i32,
    ("cmhi", 64, 64): I_CMHIv1i64,
    ("cmhi", 128, 8): I_CMHIv16i8,
    ("cmhi", 128, 16): I_CMHIv8i16,
    ("cmhi", 128, 32): I_CMHIv4i32,
    ("cmhi", 128, 64): I_CMHIv2i64,
    ("ext", 64, 8): I_EXTv8i8,
    ("ext", 128, 8): I_EXTv16i8,
    ("zip1", 64, 8): I_ZIP1v8i8,
    ("zip1", 64, 16): I_ZIP1v4i16,
    ("zip1", 64, 32): I_ZIP1v2i32,
    ("zip1", 128, 8): I_ZIP1v16i8,
    ("zip1", 128, 16): I_ZIP1v8i16,
    ("zip1", 128, 32): I_ZIP1v4i32,
    ("zip1", 128, 64): I_ZIP1v2i64,
    ("zip2", 64, 8): I_ZIP2v8i8,
    ("zip2", 64, 16): I_ZIP2v4i16,
    ("zip2", 64, 32): I_ZIP2v2i32,
    ("zip2", 128, 8): I_ZIP2v16i8,
    ("zip2", 128, 16): I_ZIP2v8i16,
    ("zip2", 128, 32): I_ZIP2v4i32,
    ("zip2", 128, 64): I_ZIP2v2i64,
    ("uzp1", 64, 8): I_UZP1v8i8,
    ("uzp1", 64, 16): I_UZP1v4i16,
    ("uzp1", 64, 32): I_UZP1v2i32,
    ("uzp1", 128, 8): I_UZP1v16i8,
    ("uzp1", 128, 16): I_UZP1v8i16,
    ("uzp1", 128, 32): I_UZP1v4i32,
    ("uzp1", 128, 64): I_UZP1v2i64,
    ("uzp2", 64, 8): I_UZP2v8i8,
    ("uzp2", 64, 16): I_UZP2v4i16,
    ("uzp2", 64, 32): I_UZP2v2i32,
    ("uzp2", 128, 8): I_UZP2v16i8,
    ("uzp2", 128, 16): I_UZP2v8i16,
    ("uzp2", 128, 32): I_UZP2v4i32,
    ("uzp2", 128, 64): I_UZP2v2i64,
    ("trn1", 64, 8): I_TRN1v8i8,
    ("trn1", 64, 16): I_TRN1v4i16,
    ("trn1", 64, 32): I_TRN1v2i32,
    ("trn1", 128, 8): I_TRN1v16i8,
    ("trn1", 128, 16): I_TRN1v8i16,
    ("trn1", 128, 32): I_TRN1v4i32,
    ("trn1", 128, 64): I_TRN1v2i64,
    ("trn2", 64, 8): I_TRN2v8i8,
    ("trn2", 64, 16): I_TRN2v4i16,
    ("trn2", 64, 32): I_TRN2v2i32,
    ("trn2", 128, 8): I_TRN2v16i8,
    ("trn2", 128, 16): I_TRN2v8i16,
    ("trn2", 128, 32): I_TRN2v4i32,
    ("trn2", 128, 64): I_TRN2v2i64,
    ("umin", 128, 32): I_UMINv4i32,
    ("umin", 128, 16): I_UMINv8i16,
    ("umin", 128, 8): I_UMINv16i8,
    ("umin", 64, 32): I_UMINv2i32,
    ("umin", 64, 16): I_UMINv4i16,
    ("umin", 64, 8): I_UMINv8i8,
    ("umax", 128, 32): I_UMAXv4i32,
    ("umax", 128, 16): I_UMAXv8i16,
    ("umax", 128, 8): I_UMAXv16i8,
    ("umax", 64, 32): I_UMAXv2i32,
    ("umax", 64, 16): I_UMAXv4i16,
    ("umax", 64, 8): I_UMAXv8i8,
    ("smin", 128, 32): I_SMINv4i32,
    ("smin", 128, 16): I_SMINv8i16,
    ("smin", 128, 8): I_SMINv16i8,
    ("smin", 64, 32): I_SMINv2i32,
    ("smin", 64, 16): I_SMINv4i16,
    ("smin", 64, 8): I_SMINv8i8,
    ("smax", 128, 32): I_SMAXv4i32,
    ("smax", 128, 16): I_SMAXv8i16,
    ("smax", 128, 8): I_SMAXv16i8,
    ("smax", 64, 32): I_SMAXv2i32,
    ("smax", 64, 16): I_SMAXv4i16,
    ("smax", 64, 8): I_SMAXv8i8,
    ("abs", 128, 64): I_ABSv2i64,
    ("abs", 128, 32): I_ABSv4i32,
    ("abs", 128, 16): I_ABSv8i16,
    ("abs", 128, 8): I_ABSv16i8,
    ("abs", 64, 64): I_ABSv1i64,
    ("abs", 64, 32): I_ABSv2i32,
    ("abs", 64, 16): I_ABSv4i16,
    ("abs", 64, 8): I_ABSv8i8,
    ("rev64", 128, 8): I_REV64v16i8,
    ("rev64", 64, 8): I_REV64v8i8,
    ("rev32", 128, 8): I_REV32v16i8,
    ("rev32", 64, 8): I_REV32v8i8,
    ("rev16", 128, 8): I_REV16v16i8,
    ("rev16", 64, 8): I_REV16v8i8,
    ("and", 64, 8): I_ANDv8i8,
    ("and", 128, 8): I_ANDv16i8,
    ("orr", 64, 8): I_ORRv8i8,
    ("orr", 128, 8): I_ORRv16i8,
    ("eor", 64, 8): I_EORv8i8,
    ("eor", 128, 8): I_EORv16i8,
    ("add", 64, 8): I_ADDv8i8,
    ("add", 64, 16): I_ADDv4i16,
    ("add", 64, 32): I_ADDv2i32,
    ("add", 64, 64): I_ADDv1i64,
    ("add", 128, 8): I_ADDv16i8,
    ("add", 128, 16): I_ADDv8i16,
    ("add", 128, 32): I_ADDv4i32,
    ("add", 128, 64): I_ADDv2i64,
    ("sub", 64, 8): I_SUBv8i8,
    ("sub", 64, 16): I_SUBv4i16,
    ("sub", 64, 32): I_SUBv2i32,
    ("sub", 64, 64): I_SUBv1i64,
    ("sub", 128, 8): I_SUBv16i8,
    ("sub", 128, 16): I_SUBv8i16,
    ("sub", 128, 32): I_SUBv4i32,
    ("sub", 128, 64): I_SUBv2i64,
    ("mul", 64, 8): I_MULv8i8,
    ("mul", 64, 16): I_MULv4i16,
    ("mul", 64, 32): I_MULv2i32,
    ("mul", 128, 8): I_MULv16i8,
    ("mul", 128, 16): I_MULv8i16,
    ("mul", 128, 32): I_MULv4i32,
    ("neg", 64, 8): I_NEGv8i8,
    ("neg", 64, 16): I_NEGv4i16,
    ("neg", 64, 32): I_NEGv2i32,
    ("neg", 64, 64): I_NEGv1i64,
    ("neg", 128, 8): I_NEGv16i8,
    ("neg", 128, 16): I_NEGv8i16,
    ("neg", 128, 32): I_NEGv4i32,
    ("neg", 128, 64): I_NEGv2i64,
    ("sshl", 64, 8): I_SSHLv8i8,
    ("sshl", 64, 16): I_SSHLv4i16,
    ("sshl", 64, 32): I_SSHLv2i32,
    ("sshl", 64, 64): I_SSHLv1i64,
    ("sshl", 128, 8): I_SSHLv16i8,
    ("sshl", 128, 16): I_SSHLv8i16,
    ("sshl", 128, 32): I_SSHLv4i32,
    ("sshl", 128, 64): I_SSHLv2i64,
    ("ushl", 64, 8): I_USHLv8i8,
    ("ushl", 64, 16): I_USHLv4i16,
    ("ushl", 64, 32): I_USHLv2i32,
    ("ushl", 64, 64): I_USHLv1i64,
    ("ushl", 128, 8): I_USHLv16i8,
    ("ushl", 128, 16): I_USHLv8i16,
    ("ushl", 128, 32): I_USHLv4i32,
    ("ushl", 128, 64): I_USHLv2i64,
    ("shl", 64, 8): I_SHLv8i8_shift,
    ("shl", 64, 16): I_SHLv4i16_shift,
    ("shl", 64, 32): I_SHLv2i32_shift,
    ("shl", 128, 8): I_SHLv16i8_shift,
    ("shl", 128, 16): I_SHLv8i16_shift,
    ("shl", 128, 32): I_SHLv4i32_shift,
    ("shl", 128, 64): I_SHLv2i64_shift,
    ("ushr", 64, 8): I_USHRv8i8_shift,
    ("ushr", 64, 16): I_USHRv4i16_shift,
    ("ushr", 64, 32): I_USHRv2i32_shift,
    ("ushr", 128, 8): I_USHRv16i8_shift,
    ("ushr", 128, 16): I_USHRv8i16_shift,
    ("ushr", 128, 32): I_USHRv4i32_shift,
    ("ushr", 128, 64): I_USHRv2i64_shift,
    ("sshr", 64, 8): I_SSHRv8i8_shift,
    ("sshr", 64, 16): I_SSHRv4i16_shift,
    ("sshr", 64, 32): I_SSHRv2i32_shift,
    ("sshr", 128, 8): I_SSHRv16i8_shift,
    ("sshr", 128, 16): I_SSHRv8i16_shift,
    ("sshr", 128, 32): I_SSHRv4i32_shift,
    ("sshr", 128, 64): I_SSHRv2i64_shift,
}
# Casts with both input and live result in D. The assembly still names
# the whole Q destination for extensions and Q source for narrowing.
LOW_CASTS = {
    I_SSHLLv8i8_shift: _I.I_SSHLLv8i8_shift_D,
    I_SSHLLv4i16_shift: _I.I_SSHLLv4i16_shift_D,
    I_USHLLv8i8_shift: _I.I_USHLLv8i8_shift_D,
    I_USHLLv4i16_shift: _I.I_USHLLv4i16_shift_D,
    I_XTNv8i8: _I.I_XTNv8i8_D,
    I_XTNv4i16: _I.I_XTNv4i16_D,
    I_XTNv2i32: _I.I_XTNv2i32_D,
}
VECTOR_FORMS = {name: form for form, name in VECTOR_ALU.items()}
VECTOR_FORMS.update({low: VECTOR_FORMS[name] for name, low in LOW_CASTS.items()})


# Operation, vector bits, lane bits, and for DUP the source width
# (zero for a general register). A D lane never needs a full Q input.
LANE_FORMS = {
    ("mov", 32, 32, 128): I_DUPi32,
    ("mov", 32, 32, 64): I_DUPi32_D,
    ("ins", 64, 32, 64): I_INSvi32lane_D,
    ("ins", 128, 32, 128): I_INSvi32lane,
    ("ins", 128, 64, 128): I_INSvi64lane,
    ("mov", 64, 64, 128): I_DUPi64,
    ("ins", 64, 8, 0): I_INSvi8gpr_D,
    ("umov", 64, 8, 0): I_UMOVvi8_D,
    ("dup", 64, 8, 0): I_DUPv8i8gpr,
    ("dup", 64, 8, 64): I_DUPv8i8lane_D,
    ("dup", 64, 8, 128): I_DUPv8i8lane,
    ("ins", 64, 16, 0): I_INSvi16gpr_D,
    ("umov", 64, 16, 0): I_UMOVvi16_D,
    ("dup", 64, 16, 0): I_DUPv4i16gpr,
    ("dup", 64, 16, 64): I_DUPv4i16lane_D,
    ("dup", 64, 16, 128): I_DUPv4i16lane,
    ("ins", 64, 32, 0): I_INSvi32gpr_D,
    ("umov", 64, 32, 0): I_UMOVvi32_D,
    ("dup", 64, 32, 0): I_DUPv2i32gpr,
    ("dup", 64, 32, 64): I_DUPv2i32lane_D,
    ("dup", 64, 32, 128): I_DUPv2i32lane,
    ("ins", 64, 64, 0): I_INSvi64gpr_D,
    ("umov", 64, 64, 0): I_UMOVvi64_D,
    ("ins", 128, 8, 0): I_INSvi8gpr,
    ("umov", 128, 8, 0): I_UMOVvi8,
    ("dup", 128, 8, 0): I_DUPv16i8gpr,
    ("dup", 128, 8, 64): I_DUPv16i8lane_D,
    ("dup", 128, 8, 128): I_DUPv16i8lane,
    ("ins", 128, 16, 0): I_INSvi16gpr,
    ("umov", 128, 16, 0): I_UMOVvi16,
    ("dup", 128, 16, 0): I_DUPv8i16gpr,
    ("dup", 128, 16, 64): I_DUPv8i16lane_D,
    ("dup", 128, 16, 128): I_DUPv8i16lane,
    ("ins", 128, 32, 0): I_INSvi32gpr,
    ("umov", 128, 32, 0): I_UMOVvi32,
    ("dup", 128, 32, 0): I_DUPv4i32gpr,
    ("dup", 128, 32, 64): I_DUPv4i32lane_D,
    ("dup", 128, 32, 128): I_DUPv4i32lane,
    ("ins", 128, 64, 0): I_INSvi64gpr,
    ("umov", 128, 64, 0): I_UMOVvi64,
    ("dup", 128, 64, 0): I_DUPv2i64gpr,
    ("dup", 128, 64, 64): I_DUPv2i64lane_D,
    ("dup", 128, 64, 128): I_DUPv2i64lane,
}
LANE_OPERATIONS = {name: form for form, name in LANE_FORMS.items()}


# Immediate moves keyed by opcode. Selection uses the reverse map.
# The third field is the interpretation of the optional shift operand.
VECTOR_IMMEDIATES = {
    I_MOVIv8b_ns: ("movi", "8b", ""),
    I_MOVIv16b_ns: ("movi", "16b", ""),
    I_MOVIv2d_ns: ("movi", "2d", ""),
    I_FMOVv2f32_ns: ("fmov", "2s", ""),
    I_FMOVv4f32_ns: ("fmov", "4s", ""),
    I_FMOVv2f64_ns: ("fmov", "2d", ""),
    I_MOVIv2i32: ("movi", "2s", "lsl"),
    I_MOVIv4i32: ("movi", "4s", "lsl"),
    I_MOVIv4i16: ("movi", "4h", "lsl"),
    I_MOVIv8i16: ("movi", "8h", "lsl"),
    I_MOVIv2s_msl: ("movi", "2s", "msl"),
    I_MOVIv4s_msl: ("movi", "4s", "msl"),
    I_MVNIv2i32: ("mvni", "2s", "lsl"),
    I_MVNIv4i32: ("mvni", "4s", "lsl"),
    I_MVNIv4i16: ("mvni", "4h", "lsl"),
    I_MVNIv8i16: ("mvni", "8h", "lsl"),
    I_MVNIv2s_msl: ("mvni", "2s", "msl"),
    I_MVNIv4s_msl: ("mvni", "4s", "msl"),
}
VECTOR_MOVE = {form: name for name, form in VECTOR_IMMEDIATES.items()}


# No ordinary loads, stores, calls or implicit flag traffic. TLS_IE
# reads only a fixed offset in the GOT.
PURE = frozenset(
    (
        *CRC32.values(),
        I_ADRP,
        THREAD_POINTER,
        TLS_IE,
        TLS_LE,
        MOVaddr,
        MOVi32imm,
        MOVi64imm,
        I_ADDWrs,
        I_ADDXrs,
        I_ADDWrx,
        I_ADDXrx,
        I_ADDWri,
        I_ADDXri,
        I_SUBWrs,
        I_SUBXrs,
        I_SUBWrx,
        I_SUBXrx,
        I_SUBWri,
        I_SUBXri,
        I_ANDWrs,
        I_ANDXrs,
        I_ANDWri,
        I_ANDXri,
        I_ORRWrs,
        I_ORRXrs,
        I_ORRWri,
        I_ORRXri,
        I_EORWrs,
        I_EORXrs,
        I_EORWri,
        I_EORXri,
        I_ORNWrs,
        I_ORNXrs,
        I_BICWrs,
        I_BICXrs,
        I_EONWrs,
        I_EONXrs,
        I_UBFMWri,
        I_UBFMXri,
        I_SBFMWri,
        I_SBFMXri,
        I_EXTRWrri,
        I_EXTRXrri,
        I_LSLVWr,
        I_LSLVXr,
        I_LSRVWr,
        I_LSRVXr,
        I_ASRVWr,
        I_ASRVXr,
        I_RORVWr,
        I_RORVXr,
        I_RBITWr,
        I_RBITXr,
        I_CLZWr,
        I_CLZXr,
        I_REV16Wr,
        I_REVWr,
        I_REVXr,
        I_MADDWrrr,
        I_MADDXrrr,
        I_MSUBWrrr,
        I_MSUBXrrr,
        I_UMULHrr,
        I_SMULHrr,
        I_UMADDLrrr,
        I_SMADDLrrr,
        *DIVISIONS,
        I_MOVNWi,
        I_MOVNXi,
        *LANE_FORMS.values(),
        *VECTOR_FORMS,
        *REDUCTIONS.values(),
        *VECTOR_IMMEDIATES,
        I_MOVZWi,
        I_MOVZXi,
        I_MOVKWi,
        I_MOVKXi,
    )
)

FLAG_SETTING_FORMS: Mapping[OperationName, MIOperationName] = frozendict(
    {
        I_ADDWri: I_ADDSWri,
        I_ADDXri: I_ADDSXri,
        I_ADDWrs: I_ADDSWrs,
        I_ADDXrs: I_ADDSXrs,
        I_ADDWrx: I_ADDSWrx,
        I_ADDXrx: I_ADDSXrx,
        I_SUBWri: I_SUBSWri,
        I_SUBXri: I_SUBSXri,
        I_SUBWrs: I_SUBSWrs,
        I_SUBXrs: I_SUBSXrs,
        I_SUBWrx: I_SUBSWrx,
        I_SUBXrx: I_SUBSXrx,
        I_ANDWri: I_ANDSWri,
        I_ANDXri: I_ANDSXri,
        I_ANDWrs: I_ANDSWrs,
        I_ANDXrs: I_ANDSXrs,
    }
)

# Use EQ and NE for the zero and nonzero forms. Inversion then toggles
# the same bit as it does for Bcc.
BIT_TESTS = (I_TBZW, I_TBZX, I_TBNZW, I_TBNZX)
REGISTER_CONDITIONS: Mapping[OperationName, int] = frozendict(
    {
        I_CBZW: 0,
        I_CBZX: 0,
        I_CBNZW: 1,
        I_CBNZX: 1,
        I_TBZW: 0,
        I_TBZX: 0,
        I_TBNZW: 1,
        I_TBNZX: 1,
    }
)

CONDITIONS = (
    "eq",
    "ne",
    "hs",
    "lo",
    "mi",
    "pl",
    "vs",
    "vc",
    "hi",
    "ls",
    "ge",
    "lt",
    "gt",
    "le",
    "al",
    "nv",
)
