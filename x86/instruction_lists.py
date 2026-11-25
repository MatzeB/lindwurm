"""Hand-maintained lists of x86 instructions, for what the tablegen tables
do not describe. LLVM keeps the same knowledge in C++ switches of
X86InstrInfo.cpp.
"""

from __future__ import annotations

import builtins
from typing import TYPE_CHECKING, cast

from ir.ir import Operation
from mir.mioperation import MIOperationName, ReadRegister

from .gen import instructions as ins
from .gen.instructions import (
    I_MOV8mi,
    I_MOV8mr,
    I_MOV8rm,
    I_MOV16mi,
    I_MOV16mr,
    I_MOV16rm,
    I_MOV32mi,
    I_MOV32mr,
    I_MOV32rm,
    I_MOV64mi32,
    I_MOV64mr,
    I_MOV64rm,
    I_MOVAPDmr,
    I_MOVAPDrm,
    I_MOVAPSmr,
    I_MOVAPSrm,
    I_MOVDQAmr,
    I_MOVDQArm,
    I_MOVDQUmr,
    I_MOVDQUrm,
    I_MOVSDmr,
    I_MOVSDrm,
    I_MOVSSmr,
    I_MOVSSrm,
    I_MOVUPDmr,
    I_MOVUPDrm,
    I_MOVUPSmr,
    I_MOVUPSrm,
    I_VMOVAPDmr,
    I_VMOVAPDrm,
    I_VMOVAPDYmr,
    I_VMOVAPDYrm,
    I_VMOVAPSmr,
    I_VMOVAPSrm,
    I_VMOVAPSYmr,
    I_VMOVAPSYrm,
    I_VMOVDQAmr,
    I_VMOVDQArm,
    I_VMOVDQAYmr,
    I_VMOVDQAYrm,
    I_VMOVDQUmr,
    I_VMOVDQUrm,
    I_VMOVDQUYmr,
    I_VMOVDQUYrm,
    I_VMOVSDmr,
    I_VMOVSDrm,
    I_VMOVSSmr,
    I_VMOVSSrm,
    I_VMOVUPDmr,
    I_VMOVUPDrm,
    I_VMOVUPDYmr,
    I_VMOVUPDYrm,
    I_VMOVUPSmr,
    I_VMOVUPSrm,
    I_VMOVUPSYmr,
    I_VMOVUPSYrm,
)
from .operands import ImmediateSource2Properties

# PEP 814's builtin is available from Python 3.15; older typing stubs and
# supported runtimes use dict's generic parameters and read API.
if TYPE_CHECKING or not hasattr(builtins, "frozendict"):
    frozendict = dict

# Instructions that write only the low lanes of their XMM destination and keep
# the rest, so that they wait for its last value
# (`X86InstrInfo::hasPartialRegUpdate()`, x86/false_dependencies.py).
PARTIAL_REGISTER_UPDATES: frozenset[MIOperationName] = frozenset(
    {
        ins.I_CVTSI2SSrr,
        ins.I_CVTSI2SSrm,
        ins.I_CVTSI642SSrr,
        ins.I_CVTSI642SSrm,
        ins.I_CVTSI2SDrr,
        ins.I_CVTSI2SDrm,
        ins.I_CVTSI642SDrr,
        ins.I_CVTSI642SDrm,
        ins.I_CVTSD2SSrr,
        ins.I_CVTSD2SSrm,
        ins.I_CVTSS2SDrr,
        ins.I_CVTSS2SDrm,
        ins.I_SQRTSSr,
        ins.I_SQRTSSm,
        ins.I_SQRTSDr,
        ins.I_SQRTSDm,
        ins.I_RCPSSr,
        ins.I_RCPSSm,
        ins.I_RSQRTSSr,
        ins.I_RSQRTSSm,
        ins.I_ROUNDSSri,
        ins.I_ROUNDSSmi,
        ins.I_ROUNDSDri,
        ins.I_ROUNDSDmi,
    }
)


# What x86/flags.py splits a memory comparison into to recompute its flags:
# memory opcode -> (exact-width load, register opcode, memory is left operand).
# In particular CMP rm and CMP mr must retain their subtraction direction.
UNFOLD_COMPARISON: frozendict[
    MIOperationName, tuple[MIOperationName, MIOperationName, bool]
] = frozendict(
    {
        ins.I_CMP8rm: (ins.I_MOVZX32rm8, ins.I_CMP8rr, False),
        ins.I_CMP8mr: (ins.I_MOVZX32rm8, ins.I_CMP8rr, True),
        ins.I_CMP8mi: (ins.I_MOVZX32rm8, ins.I_CMP8ri, True),
        ins.I_TEST8mr: (ins.I_MOVZX32rm8, ins.I_TEST8rr, True),
        ins.I_TEST8mi: (ins.I_MOVZX32rm8, ins.I_TEST8ri, True),
        ins.I_CMP16rm: (ins.I_MOVZX32rm16, ins.I_CMP16rr, False),
        ins.I_CMP16mr: (ins.I_MOVZX32rm16, ins.I_CMP16rr, True),
        ins.I_CMP16mi: (ins.I_MOVZX32rm16, ins.I_CMP16ri, True),
        ins.I_TEST16mr: (ins.I_MOVZX32rm16, ins.I_TEST16rr, True),
        ins.I_TEST16mi: (ins.I_MOVZX32rm16, ins.I_TEST16ri, True),
        ins.I_CMP32rm: (ins.I_MOV32rm, ins.I_CMP32rr, False),
        ins.I_CMP32mr: (ins.I_MOV32rm, ins.I_CMP32rr, True),
        ins.I_CMP32mi: (ins.I_MOV32rm, ins.I_CMP32ri, True),
        ins.I_TEST32mr: (ins.I_MOV32rm, ins.I_TEST32rr, True),
        ins.I_TEST32mi: (ins.I_MOV32rm, ins.I_TEST32ri, True),
        ins.I_CMP64rm: (ins.I_MOV64rm, ins.I_CMP64rr, False),
        ins.I_CMP64mr: (ins.I_MOV64rm, ins.I_CMP64rr, True),
        ins.I_CMP64mi32: (ins.I_MOV64rm, ins.I_CMP64ri32, True),
        ins.I_TEST64mr: (ins.I_MOV64rm, ins.I_TEST64rr, True),
        ins.I_TEST64mi32: (ins.I_MOV64rm, ins.I_TEST64ri32, True),
        # Floating-point comparisons with a loaded second operand (miniAMR). The
        # signaling comis forms, which selection does not make, also read MXCSR.
        ins.I_UCOMISSrm: (ins.I_MOVSSrm, ins.I_UCOMISSrr, False),
        ins.I_UCOMISDrm: (ins.I_MOVSDrm, ins.I_UCOMISDrr, False),
        ins.I_VUCOMISSrm: (ins.I_VMOVSSrm, ins.I_VUCOMISSrr, False),
        ins.I_VUCOMISDrm: (ins.I_VMOVSDrm, ins.I_VUCOMISDrr, False),
    }
)

# The same for an instruction updating memory: memory opcode -> (load,
# register operation, store). Narrow loads zero-extend their register, but
# the computation and store retain the memory width so flags remain exact.
UNFOLD_READ_MODIFY_WRITE: frozendict[
    MIOperationName, tuple[MIOperationName, MIOperationName, MIOperationName]
] = frozendict(
    {
        ins.I_ADD8mi: (ins.I_MOVZX32rm8, ins.I_ADD8ri, ins.I_MOV8mr),
        ins.I_ADD8mr: (ins.I_MOVZX32rm8, ins.I_ADD8rr, ins.I_MOV8mr),
        ins.I_ADD16mi: (ins.I_MOVZX32rm16, ins.I_ADD16ri, ins.I_MOV16mr),
        ins.I_ADD16mr: (ins.I_MOVZX32rm16, ins.I_ADD16rr, ins.I_MOV16mr),
        ins.I_SUB8mi: (ins.I_MOVZX32rm8, ins.I_SUB8ri, ins.I_MOV8mr),
        ins.I_SUB8mr: (ins.I_MOVZX32rm8, ins.I_SUB8rr, ins.I_MOV8mr),
        ins.I_SUB16mi: (ins.I_MOVZX32rm16, ins.I_SUB16ri, ins.I_MOV16mr),
        ins.I_SUB16mr: (ins.I_MOVZX32rm16, ins.I_SUB16rr, ins.I_MOV16mr),
        ins.I_AND8mi: (ins.I_MOVZX32rm8, ins.I_AND8ri, ins.I_MOV8mr),
        ins.I_AND8mr: (ins.I_MOVZX32rm8, ins.I_AND8rr, ins.I_MOV8mr),
        ins.I_AND16mi: (ins.I_MOVZX32rm16, ins.I_AND16ri, ins.I_MOV16mr),
        ins.I_AND16mr: (ins.I_MOVZX32rm16, ins.I_AND16rr, ins.I_MOV16mr),
        ins.I_OR8mi: (ins.I_MOVZX32rm8, ins.I_OR8ri, ins.I_MOV8mr),
        ins.I_OR8mr: (ins.I_MOVZX32rm8, ins.I_OR8rr, ins.I_MOV8mr),
        ins.I_OR16mi: (ins.I_MOVZX32rm16, ins.I_OR16ri, ins.I_MOV16mr),
        ins.I_OR16mr: (ins.I_MOVZX32rm16, ins.I_OR16rr, ins.I_MOV16mr),
        ins.I_XOR8mi: (ins.I_MOVZX32rm8, ins.I_XOR8ri, ins.I_MOV8mr),
        ins.I_XOR8mr: (ins.I_MOVZX32rm8, ins.I_XOR8rr, ins.I_MOV8mr),
        ins.I_XOR16mi: (ins.I_MOVZX32rm16, ins.I_XOR16ri, ins.I_MOV16mr),
        ins.I_XOR16mr: (ins.I_MOVZX32rm16, ins.I_XOR16rr, ins.I_MOV16mr),
        ins.I_ADD32mi: (ins.I_MOV32rm, ins.I_ADD32ri, ins.I_MOV32mr),
        ins.I_ADD32mr: (ins.I_MOV32rm, ins.I_ADD32rr, ins.I_MOV32mr),
        ins.I_ADD64mi32: (ins.I_MOV64rm, ins.I_ADD64ri32, ins.I_MOV64mr),
        ins.I_ADD64mr: (ins.I_MOV64rm, ins.I_ADD64rr, ins.I_MOV64mr),
        ins.I_SUB32mi: (ins.I_MOV32rm, ins.I_SUB32ri, ins.I_MOV32mr),
        ins.I_SUB32mr: (ins.I_MOV32rm, ins.I_SUB32rr, ins.I_MOV32mr),
        ins.I_SUB64mi32: (ins.I_MOV64rm, ins.I_SUB64ri32, ins.I_MOV64mr),
        ins.I_SUB64mr: (ins.I_MOV64rm, ins.I_SUB64rr, ins.I_MOV64mr),
        ins.I_AND32mi: (ins.I_MOV32rm, ins.I_AND32ri, ins.I_MOV32mr),
        ins.I_AND32mr: (ins.I_MOV32rm, ins.I_AND32rr, ins.I_MOV32mr),
        ins.I_AND64mi32: (ins.I_MOV64rm, ins.I_AND64ri32, ins.I_MOV64mr),
        ins.I_AND64mr: (ins.I_MOV64rm, ins.I_AND64rr, ins.I_MOV64mr),
        ins.I_OR32mi: (ins.I_MOV32rm, ins.I_OR32ri, ins.I_MOV32mr),
        ins.I_OR32mr: (ins.I_MOV32rm, ins.I_OR32rr, ins.I_MOV32mr),
        ins.I_OR64mi32: (ins.I_MOV64rm, ins.I_OR64ri32, ins.I_MOV64mr),
        ins.I_OR64mr: (ins.I_MOV64rm, ins.I_OR64rr, ins.I_MOV64mr),
        ins.I_XOR32mi: (ins.I_MOV32rm, ins.I_XOR32ri, ins.I_MOV32mr),
        ins.I_XOR32mr: (ins.I_MOV32rm, ins.I_XOR32rr, ins.I_MOV32mr),
        ins.I_XOR64mi32: (ins.I_MOV64rm, ins.I_XOR64ri32, ins.I_MOV64mr),
        ins.I_XOR64mr: (ins.I_MOV64rm, ins.I_XOR64rr, ins.I_MOV64mr),
    }
)


# Instructions whose flags describe their result the way `test r, r` would:
# opcode -> (whether all of them, width). After `and`, `or` and `xor` they are
# the same flags, OF and CF cleared; after the arithmetic ones only ZF and SF
# are, OF and CF being overflow and carry (x86/isel/__init__.py, x86/flags.py).
FLAG_PRODUCERS: frozendict[MIOperationName, tuple[bool, int]] = frozendict(
    {
        # BLSR's, BLSI's and BLSMSK's CF tests the input, and PF is undefined.
        # Only ZF/SF match TEST; BLSMSK clears ZF, its result never being zero.
        ins.I_BLSR32rr: (False, 32),
        ins.I_BLSR32rm: (False, 32),
        ins.I_BLSR64rr: (False, 64),
        ins.I_BLSR64rm: (False, 64),
        ins.I_BLSI32rr: (False, 32),
        ins.I_BLSI32rm: (False, 32),
        ins.I_BLSI64rr: (False, 64),
        ins.I_BLSI64rm: (False, 64),
        ins.I_BLSMSK32rr: (False, 32),
        ins.I_BLSMSK32rm: (False, 32),
        ins.I_BLSMSK64rr: (False, 64),
        ins.I_BLSMSK64rm: (False, 64),
        # BZHI's CF says whether its index was beyond the width, and PF is
        # undefined.
        ins.I_BZHI32rr: (False, 32),
        ins.I_BZHI32rm: (False, 32),
        ins.I_BZHI64rr: (False, 64),
        ins.I_BZHI64rm: (False, 64),
        # ANDN clears OF and CF as AND does, but its PF is undefined.
        ins.I_ANDN32rr: (False, 32),
        ins.I_ANDN32rm: (False, 32),
        ins.I_ANDN64rr: (False, 64),
        ins.I_ANDN64rm: (False, 64),
        ins.I_ADD32rr: (False, 32),
        ins.I_ADD32rm: (False, 32),
        ins.I_ADD32ri: (False, 32),
        ins.I_ADD64rr: (False, 64),
        ins.I_ADD64rm: (False, 64),
        ins.I_ADD64ri32: (False, 64),
        ins.I_SUB32rr: (False, 32),
        ins.I_SUB32rm: (False, 32),
        ins.I_SUB32ri: (False, 32),
        ins.I_SUB64rr: (False, 64),
        ins.I_SUB64rm: (False, 64),
        ins.I_SUB64ri32: (False, 64),
        # The byte forms are those of boolean logic (`_BYTE_LOGIC` in
        # x86/isel/__init__.py).
        ins.I_AND8rr: (True, 8),
        ins.I_AND8ri: (True, 8),
        ins.I_OR8rr: (True, 8),
        ins.I_OR8ri: (True, 8),
        ins.I_XOR8rr: (True, 8),
        ins.I_XOR8ri: (True, 8),
        ins.I_AND32rr: (True, 32),
        ins.I_AND32rm: (True, 32),
        ins.I_AND32ri: (True, 32),
        ins.I_AND64rr: (True, 64),
        ins.I_AND64rm: (True, 64),
        ins.I_AND64ri32: (True, 64),
        ins.I_OR32rr: (True, 32),
        ins.I_OR32rm: (True, 32),
        ins.I_OR32ri: (True, 32),
        ins.I_OR64rr: (True, 64),
        ins.I_OR64rm: (True, 64),
        ins.I_OR64ri32: (True, 64),
        ins.I_XOR32rr: (True, 32),
        ins.I_XOR32rm: (True, 32),
        ins.I_XOR32ri: (True, 32),
        ins.I_XOR64rr: (True, 64),
        ins.I_XOR64rm: (True, 64),
        ins.I_XOR64ri32: (True, 64),
        ins.I_NEG32r: (False, 32),
        ins.I_NEG64r: (False, 64),
        ins.I_INC32r: (False, 32),
        ins.I_INC64r: (False, 64),
        ins.I_DEC32r: (False, 32),
        ins.I_DEC64r: (False, 64),
        # Bit-extraction equality reads ZF after SBB $0. A later clobber can
        # recover ZF/SF from the difference, but never CF/OF from TEST.
        ins.I_SBB32ri: (False, 32),
        ins.I_SBB64ri32: (False, 64),
    }
)

_SHIFT_FLAG_WIDTHS = frozendict(
    {
        ins.I_SHL32ri: 32,
        ins.I_SHR32ri: 32,
        ins.I_SAR32ri: 32,
        ins.I_SHL64ri: 64,
        ins.I_SHR64ri: 64,
        ins.I_SAR64ri: 64,
    }
)


def flag_producer_kind(operation: Operation) -> tuple[bool, int] | None:
    """Whether result flags match TEST, or just its ZF/SF, and at what width.

    Immediate shifts set ZF/SF only when the hardware-masked count is nonzero.
    Variable shifts, rotates and BMI2 shifts cannot promise those result flags.
    Keep this check shared by selection and scheduler flag reconstruction.
    """
    width = _SHIFT_FLAG_WIDTHS.get(operation.name)
    if width is not None:
        count = cast(ImmediateSource2Properties, operation.properties).src2
        return (False, width) if count & (width - 1) else None
    return FLAG_PRODUCERS.get(operation.name)


# Subtractions and the comparisons that set the same flags without the
# difference (x86/cse.py, x86/flags.py).
COMPARISON_OF_SUBTRACTION: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_SUB32rr: ins.I_CMP32rr,
        ins.I_SUB32ri: ins.I_CMP32ri,
        ins.I_SUB64rr: ins.I_CMP64rr,
        ins.I_SUB64ri32: ins.I_CMP64ri32,
    }
)

# Extensions of a register or memory operand: opcode -> (bits read, whether
# they extend the sign, width extended to). The 32-bit `movsx` forms extend
# the sign to bit 31 only, and writing the 32-bit register clears the rest
# (x86/extension.py, x86/combine.py).
EXTENSIONS: frozendict[MIOperationName, tuple[int, bool, int]] = frozendict(
    {
        ins.I_MOVZX32rr8: (8, False, 64),
        ins.I_MOVZX32rm8: (8, False, 64),
        ins.I_MOVZX32rr16: (16, False, 64),
        ins.I_MOVZX32rm16: (16, False, 64),
        ins.I_MOVSX32rr8: (8, True, 32),
        ins.I_MOVSX32rm8: (8, True, 32),
        ins.I_MOVSX32rr16: (16, True, 32),
        ins.I_MOVSX32rm16: (16, True, 32),
        ins.I_MOVSX64rr8: (8, True, 64),
        ins.I_MOVSX64rm8: (8, True, 64),
        ins.I_MOVSX64rr16: (16, True, 64),
        ins.I_MOVSX64rm16: (16, True, 64),
        ins.I_MOVSX64rr32: (32, True, 64),
        ins.I_MOVSX64rm32: (32, True, 64),
    }
)

# The register forms among them.
REGISTER_EXTENSIONS: frozendict[MIOperationName, tuple[int, bool, int]] = frozendict(
    {
        name: extension
        for name, extension in EXTENSIONS.items()
        if isinstance(name.OP_src, ReadRegister)
    }
)

# `and`, `or` and `xor` of two registers: opcode -> (whether `and`, width)
# (x86/extension.py).
BITWISE: frozendict[MIOperationName, tuple[bool, int]] = frozendict(
    {
        ins.I_AND32rr: (True, 32),
        ins.I_AND64rr: (True, 64),
        ins.I_OR32rr: (False, 32),
        ins.I_OR64rr: (False, 64),
        ins.I_XOR32rr: (False, 32),
        ins.I_XOR64rr: (False, 64),
    }
)

# The VEX forms of SSE instructions, which x86/vex.py selects in functions
# that may use AVX. First those of copies and stack accesses, also the ones
# register allocation adds.
VEX_MOVES: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_MOVAPSrr: ins.I_VMOVAPSrr,
        ins.I_MOVSSrr: ins.I_VMOVSSrr,
        ins.I_MOVSDrr: ins.I_VMOVSDrr,
        ins.I_MOVSSrm: ins.I_VMOVSSrm,
        ins.I_MOVSDrm: ins.I_VMOVSDrm,
        ins.I_MOVUPSrm: ins.I_VMOVUPSrm,
        ins.I_MOVSSmr: ins.I_VMOVSSmr,
        ins.I_MOVSDmr: ins.I_VMOVSDmr,
        ins.I_MOVUPSmr: ins.I_VMOVUPSmr,
        ins.I_MOVHPSmr: ins.I_VMOVHPSmr,
        ins.I_MOV64toPQIrr: ins.I_VMOV64toPQIrr,
        ins.I_MOVPQIto64rr: ins.I_VMOVPQIto64rr,
        ins.I_MOVDI2PDIrr: ins.I_VMOVDI2PDIrr,
        ins.I_MOVPDI2DIrr: ins.I_VMOVPDI2DIrr,
    }
)

# The same operands in both forms, besides the moves; the VEX destination is
# untied.
VEX_SAME_INPUTS: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_PMULLDrm: ins.I_VPMULLDrm,
        ins.I_PMADDWDrm: ins.I_VPMADDWDrm,
        ins.I_MOV64toPQIrm: ins.I_VMOV64toPQIrm,
        ins.I_MOVDI2PDIrm: ins.I_VMOVDI2PDIrm,
        ins.I_MOVHPDrm: ins.I_VMOVHPDrm,
        ins.I_MOVLPDrm: ins.I_VMOVLPDrm,
        ins.I_INSERTPSrmi: ins.I_VINSERTPSrmi,
        ins.I_PINSRBrmi: ins.I_VPINSRBrmi,
        ins.I_PINSRWrmi: ins.I_VPINSRWrmi,
        ins.I_PINSRDrmi: ins.I_VPINSRDrmi,
        ins.I_PINSRQrmi: ins.I_VPINSRQrmi,
        ins.I_CMPSSrri: ins.I_VCMPSSrri,
        ins.I_CMPSDrri: ins.I_VCMPSDrri,
        ins.I_MINSSrr: ins.I_VMINSSrr,
        ins.I_MINSDrr: ins.I_VMINSDrr,
        ins.I_MAXSSrr: ins.I_VMAXSSrr,
        ins.I_MAXSDrr: ins.I_VMAXSDrr,
        ins.I_ADDSSrr: ins.I_VADDSSrr,
        ins.I_ADDSSrm: ins.I_VADDSSrm,
        ins.I_ADDSDrr: ins.I_VADDSDrr,
        ins.I_ADDSDrm: ins.I_VADDSDrm,
        ins.I_SUBSSrr: ins.I_VSUBSSrr,
        ins.I_SUBSSrm: ins.I_VSUBSSrm,
        ins.I_SUBSDrr: ins.I_VSUBSDrr,
        ins.I_SUBSDrm: ins.I_VSUBSDrm,
        ins.I_MULSSrr: ins.I_VMULSSrr,
        ins.I_MULSSrm: ins.I_VMULSSrm,
        ins.I_MULSDrr: ins.I_VMULSDrr,
        ins.I_MULSDrm: ins.I_VMULSDrm,
        ins.I_DIVSSrr: ins.I_VDIVSSrr,
        ins.I_DIVSSrm: ins.I_VDIVSSrm,
        ins.I_DIVSDrr: ins.I_VDIVSDrr,
        ins.I_DIVSDrm: ins.I_VDIVSDrm,
        ins.I_UCOMISSrr: ins.I_VUCOMISSrr,
        ins.I_UCOMISSrm: ins.I_VUCOMISSrm,
        ins.I_UCOMISDrr: ins.I_VUCOMISDrr,
        ins.I_UCOMISDrm: ins.I_VUCOMISDrm,
        ins.I_ADDPSrr: ins.I_VADDPSrr,
        ins.I_ADDPDrr: ins.I_VADDPDrr,
        ins.I_SUBPSrr: ins.I_VSUBPSrr,
        ins.I_SUBPDrr: ins.I_VSUBPDrr,
        ins.I_MULPSrr: ins.I_VMULPSrr,
        ins.I_MULPDrr: ins.I_VMULPDrr,
        ins.I_DIVPSrr: ins.I_VDIVPSrr,
        ins.I_DIVPDrr: ins.I_VDIVPDrr,
        ins.I_MINPSrr: ins.I_VMINPSrr,
        ins.I_MINPDrr: ins.I_VMINPDrr,
        ins.I_MAXPSrr: ins.I_VMAXPSrr,
        ins.I_MAXPDrr: ins.I_VMAXPDrr,
        ins.I_MOVDDUPrr: ins.I_VMOVDDUPrr,
        ins.I_MOVSHDUPrr: ins.I_VMOVSHDUPrr,
        ins.I_MOVDDUPrm: ins.I_VMOVDDUPrm,
        ins.I_ANDPSrm: ins.I_VANDPSrm,
        ins.I_ORPSrm: ins.I_VORPSrm,
        ins.I_XORPSrm: ins.I_VXORPSrm,
        ins.I_PADDBrm: ins.I_VPADDBrm,
        ins.I_PADDWrm: ins.I_VPADDWrm,
        ins.I_PADDDrm: ins.I_VPADDDrm,
        ins.I_PADDQrm: ins.I_VPADDQrm,
        ins.I_PADDSBrm: ins.I_VPADDSBrm,
        ins.I_PADDSWrm: ins.I_VPADDSWrm,
        ins.I_PADDUSBrm: ins.I_VPADDUSBrm,
        ins.I_PADDUSWrm: ins.I_VPADDUSWrm,
        ins.I_PSUBBrm: ins.I_VPSUBBrm,
        ins.I_PSUBWrm: ins.I_VPSUBWrm,
        ins.I_PSUBDrm: ins.I_VPSUBDrm,
        ins.I_PSUBQrm: ins.I_VPSUBQrm,
        ins.I_PSUBSBrm: ins.I_VPSUBSBrm,
        ins.I_PSUBSWrm: ins.I_VPSUBSWrm,
        ins.I_PSUBUSBrm: ins.I_VPSUBUSBrm,
        ins.I_PSUBUSWrm: ins.I_VPSUBUSWrm,
        ins.I_PMULLWrm: ins.I_VPMULLWrm,
        ins.I_ADDPSrm: ins.I_VADDPSrm,
        ins.I_ADDPDrm: ins.I_VADDPDrm,
        ins.I_SUBPSrm: ins.I_VSUBPSrm,
        ins.I_SUBPDrm: ins.I_VSUBPDrm,
        ins.I_MULPSrm: ins.I_VMULPSrm,
        ins.I_MULPDrm: ins.I_VMULPDrm,
        ins.I_DIVPSrm: ins.I_VDIVPSrm,
        ins.I_DIVPDrm: ins.I_VDIVPDrm,
        ins.I_MINPSrm: ins.I_VMINPSrm,
        ins.I_MINPDrm: ins.I_VMINPDrm,
        ins.I_MAXPSrm: ins.I_VMAXPSrm,
        ins.I_MAXPDrm: ins.I_VMAXPDrm,
        ins.I_CVTTSS2SIrr: ins.I_VCVTTSS2SIrr,
        ins.I_CVTTSS2SI64rr: ins.I_VCVTTSS2SI64rr,
        ins.I_CVTTSD2SIrr: ins.I_VCVTTSD2SIrr,
        ins.I_CVTTSD2SI64rr: ins.I_VCVTTSD2SI64rr,
        ins.I_PADDBrr: ins.I_VPADDBrr,
        ins.I_PADDWrr: ins.I_VPADDWrr,
        ins.I_PADDDrr: ins.I_VPADDDrr,
        ins.I_PADDQrr: ins.I_VPADDQrr,
        ins.I_PSUBBrr: ins.I_VPSUBBrr,
        ins.I_PSUBWrr: ins.I_VPSUBWrr,
        ins.I_PSUBDrr: ins.I_VPSUBDrr,
        ins.I_PSUBQrr: ins.I_VPSUBQrr,
        ins.I_PSLLWri: ins.I_VPSLLWri,
        ins.I_PSLLDri: ins.I_VPSLLDri,
        ins.I_PSLLQri: ins.I_VPSLLQri,
        ins.I_PSRLWri: ins.I_VPSRLWri,
        ins.I_PSRLDri: ins.I_VPSRLDri,
        ins.I_PSRLQri: ins.I_VPSRLQri,
        ins.I_PSRAWri: ins.I_VPSRAWri,
        ins.I_PSRADri: ins.I_VPSRADri,
        ins.I_PSLLDQri: ins.I_VPSLLDQri,
        ins.I_PSRLDQri: ins.I_VPSRLDQri,
        ins.I_ANDPSrr: ins.I_VANDPSrr,
        ins.I_ANDNPSrr: ins.I_VANDNPSrr,
        ins.I_ORPSrr: ins.I_VORPSrr,
        ins.I_XORPSrr: ins.I_VXORPSrr,
        ins.I_SHUFPSrri: ins.I_VSHUFPSrri,
        ins.I_SHUFPDrri: ins.I_VSHUFPDrri,
        ins.I_PSHUFDri: ins.I_VPSHUFDri,
        ins.I_PSHUFLWri: ins.I_VPSHUFLWri,
        ins.I_PSHUFHWri: ins.I_VPSHUFHWri,
        ins.I_PMULLWrr: ins.I_VPMULLWrr,
        ins.I_PMULUDQrr: ins.I_VPMULUDQrr,
        ins.I_PMINSWrr: ins.I_VPMINSWrr,
        ins.I_PMAXSWrr: ins.I_VPMAXSWrr,
        ins.I_PMINUBrr: ins.I_VPMINUBrr,
        ins.I_PMAXUBrr: ins.I_VPMAXUBrr,
        ins.I_PMINSBrr: ins.I_VPMINSBrr,
        ins.I_PMAXSBrr: ins.I_VPMAXSBrr,
        ins.I_PMINUWrr: ins.I_VPMINUWrr,
        ins.I_PMAXUWrr: ins.I_VPMAXUWrr,
        ins.I_PMINSDrr: ins.I_VPMINSDrr,
        ins.I_PMAXSDrr: ins.I_VPMAXSDrr,
        ins.I_PMINUDrr: ins.I_VPMINUDrr,
        ins.I_PMAXUDrr: ins.I_VPMAXUDrr,
        ins.I_PABSBrr: ins.I_VPABSBrr,
        ins.I_PABSWrr: ins.I_VPABSWrr,
        ins.I_PABSDrr: ins.I_VPABSDrr,
        ins.I_PACKSSDWrr: ins.I_VPACKSSDWrr,
        ins.I_PACKUSDWrr: ins.I_VPACKUSDWrr,
        ins.I_PACKSSWBrr: ins.I_VPACKSSWBrr,
        ins.I_PCMPGTBrr: ins.I_VPCMPGTBrr,
        ins.I_PCMPGTWrr: ins.I_VPCMPGTWrr,
        ins.I_PCMPGTDrr: ins.I_VPCMPGTDrr,
        ins.I_PCMPGTQrr: ins.I_VPCMPGTQrr,
        ins.I_PCMPEQBrr: ins.I_VPCMPEQBrr,
        ins.I_PCMPEQWrr: ins.I_VPCMPEQWrr,
        ins.I_PCMPEQDrr: ins.I_VPCMPEQDrr,
        ins.I_PCMPEQQrr: ins.I_VPCMPEQQrr,
        ins.I_PCMPEQBrm: ins.I_VPCMPEQBrm,
        ins.I_PCMPEQWrm: ins.I_VPCMPEQWrm,
        ins.I_PCMPEQDrm: ins.I_VPCMPEQDrm,
        ins.I_PCMPEQQrm: ins.I_VPCMPEQQrm,
        ins.I_PCMPGTBrm: ins.I_VPCMPGTBrm,
        ins.I_PCMPGTWrm: ins.I_VPCMPGTWrm,
        ins.I_PCMPGTDrm: ins.I_VPCMPGTDrm,
        ins.I_PCMPGTQrm: ins.I_VPCMPGTQrm,
        ins.I_CMPPSrri: ins.I_VCMPPSrri,
        ins.I_CMPPDrri: ins.I_VCMPPDrri,
        ins.I_PMOVMSKBrr: ins.I_VPMOVMSKBrr,
        ins.I_MOVMSKPSrr: ins.I_VMOVMSKPSrr,
        ins.I_MOVMSKPDrr: ins.I_VMOVMSKPDrr,
        ins.I_PTESTrr: ins.I_VPTESTrr,
        ins.I_PUNPCKLBWrr: ins.I_VPUNPCKLBWrr,
        ins.I_PUNPCKLWDrr: ins.I_VPUNPCKLWDrr,
        ins.I_PUNPCKLDQrr: ins.I_VPUNPCKLDQrr,
        ins.I_PUNPCKLQDQrr: ins.I_VPUNPCKLQDQrr,
        ins.I_PUNPCKHBWrr: ins.I_VPUNPCKHBWrr,
        ins.I_PUNPCKHWDrr: ins.I_VPUNPCKHWDrr,
        ins.I_PUNPCKHDQrr: ins.I_VPUNPCKHDQrr,
        ins.I_PUNPCKHQDQrr: ins.I_VPUNPCKHQDQrr,
        ins.I_PSHUFBrr: ins.I_VPSHUFBrr,
        ins.I_PCLMULQDQrri: ins.I_VPCLMULQDQrri,
        ins.I_PCLMULQDQrmi: ins.I_VPCLMULQDQrmi,
        ins.I_AESENCrr: ins.I_VAESENCrr,
        ins.I_AESENCrm: ins.I_VAESENCrm,
        ins.I_AESENCLASTrr: ins.I_VAESENCLASTrr,
        ins.I_AESENCLASTrm: ins.I_VAESENCLASTrm,
        ins.I_AESDECrr: ins.I_VAESDECrr,
        ins.I_AESDECrm: ins.I_VAESDECrm,
        ins.I_AESDECLASTrr: ins.I_VAESDECLASTrr,
        ins.I_AESDECLASTrm: ins.I_VAESDECLASTrm,
        ins.I_AESIMCrr: ins.I_VAESIMCrr,
        ins.I_AESIMCrm: ins.I_VAESIMCrm,
        ins.I_AESKEYGENASSISTrri: ins.I_VAESKEYGENASSISTrri,
        ins.I_AESKEYGENASSISTrmi: ins.I_VAESKEYGENASSISTrmi,
        ins.I_PACKUSWBrr: ins.I_VPACKUSWBrr,
        ins.I_PANDrr: ins.I_VPANDrr,
        ins.I_PANDNrr: ins.I_VPANDNrr,
        ins.I_PORrr: ins.I_VPORrr,
        ins.I_PXORrr: ins.I_VPXORrr,
        ins.I_PSADBWrr: ins.I_VPSADBWrr,
        ins.I_PINSRBrri: ins.I_VPINSRBrri,
        ins.I_PINSRWrri: ins.I_VPINSRWrri,
        ins.I_PINSRDrri: ins.I_VPINSRDrri,
        ins.I_PINSRQrri: ins.I_VPINSRQrri,
        ins.I_PEXTRBrri: ins.I_VPEXTRBrri,
        ins.I_PEXTRWrri: ins.I_VPEXTRWrri,
        ins.I_PEXTRDrri: ins.I_VPEXTRDrri,
        ins.I_PEXTRQrri: ins.I_VPEXTRQrri,
        ins.I_PEXTRBmri: ins.I_VPEXTRBmri,
        ins.I_PEXTRWmri: ins.I_VPEXTRWmri,
        ins.I_PEXTRDmri: ins.I_VPEXTRDmri,
        ins.I_PEXTRQmri: ins.I_VPEXTRQmri,
        ins.I_EXTRACTPSmri: ins.I_VEXTRACTPSmri,
        ins.I_INSERTPSrri: ins.I_VINSERTPSrri,
        ins.I_PMULLDrr: ins.I_VPMULLDrr,
        ins.I_PMADDWDrr: ins.I_VPMADDWDrr,
        ins.I_PMULDQrr: ins.I_VPMULDQrr,
        ins.I_PMULHUWrr: ins.I_VPMULHUWrr,
        ins.I_PMULHWrr: ins.I_VPMULHWrr,
        ins.I_PADDUSWrr: ins.I_VPADDUSWrr,
        ins.I_PADDSBrr: ins.I_VPADDSBrr,
        ins.I_PADDSWrr: ins.I_VPADDSWrr,
        ins.I_PADDUSBrr: ins.I_VPADDUSBrr,
        ins.I_PSUBSBrr: ins.I_VPSUBSBrr,
        ins.I_PSUBSWrr: ins.I_VPSUBSWrr,
        ins.I_PSUBUSBrr: ins.I_VPSUBUSBrr,
        ins.I_PSUBUSWrr: ins.I_VPSUBUSWrr,
        ins.I_PBLENDWrri: ins.I_VPBLENDWrri,
        ins.I_BLENDPSrri: ins.I_VBLENDPSrri,
        ins.I_BLENDPDrri: ins.I_VBLENDPDrri,
        ins.I_PMOVSXBWrr: ins.I_VPMOVSXBWrr,
        ins.I_PMOVSXBDrr: ins.I_VPMOVSXBDrr,
        ins.I_PMOVSXBQrr: ins.I_VPMOVSXBQrr,
        ins.I_PMOVSXWDrr: ins.I_VPMOVSXWDrr,
        ins.I_PMOVSXWQrr: ins.I_VPMOVSXWQrr,
        ins.I_PMOVSXDQrr: ins.I_VPMOVSXDQrr,
        ins.I_PMOVZXBWrr: ins.I_VPMOVZXBWrr,
        ins.I_PMOVZXBDrr: ins.I_VPMOVZXBDrr,
        ins.I_PMOVZXBQrr: ins.I_VPMOVZXBQrr,
        ins.I_PMOVZXWDrr: ins.I_VPMOVZXWDrr,
        ins.I_PMOVZXWQrr: ins.I_VPMOVZXWQrr,
        ins.I_PMOVZXDQrr: ins.I_VPMOVZXDQrr,
        ins.I_PMOVSXBWrm: ins.I_VPMOVSXBWrm,
        ins.I_PMOVSXBDrm: ins.I_VPMOVSXBDrm,
        ins.I_PMOVSXBQrm: ins.I_VPMOVSXBQrm,
        ins.I_PMOVSXWDrm: ins.I_VPMOVSXWDrm,
        ins.I_PMOVSXWQrm: ins.I_VPMOVSXWQrm,
        ins.I_PMOVSXDQrm: ins.I_VPMOVSXDQrm,
        ins.I_PMOVZXBWrm: ins.I_VPMOVZXBWrm,
        ins.I_PMOVZXBDrm: ins.I_VPMOVZXBDrm,
        ins.I_PMOVZXBQrm: ins.I_VPMOVZXBQrm,
        ins.I_PMOVZXWDrm: ins.I_VPMOVZXWDrm,
        ins.I_PMOVZXWQrm: ins.I_VPMOVZXWQrm,
        ins.I_PMOVZXDQrm: ins.I_VPMOVZXDQrm,
        ins.I_SQRTPSr: ins.I_VSQRTPSr,
        ins.I_SQRTPDr: ins.I_VSQRTPDr,
        ins.I_ROUNDPSri: ins.I_VROUNDPSri,
        ins.I_ROUNDPDri: ins.I_VROUNDPDri,
        ins.I_ROUNDPSmi: ins.I_VROUNDPSmi,
        ins.I_ROUNDPDmi: ins.I_VROUNDPDmi,
        ins.I_CVTDQ2PSrr: ins.I_VCVTDQ2PSrr,
        ins.I_CVTDQ2PDrr: ins.I_VCVTDQ2PDrr,
        ins.I_CVTPS2PDrr: ins.I_VCVTPS2PDrr,
        ins.I_CVTPD2PSrr: ins.I_VCVTPD2PSrr,
        ins.I_CVTTPS2DQrr: ins.I_VCVTTPS2DQrr,
        ins.I_CVTTPD2DQrr: ins.I_VCVTTPD2DQrr,
    }
)

# Conversions from integers: one input in legacy form, and in VEX form
# another for the upper lanes, whose bits are arbitrary for scalar values.
VEX_INT_CONVERSIONS: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_CVTSI2SSrr: ins.I_VCVTSI2SSrr,
        ins.I_CVTSI2SDrr: ins.I_VCVTSI2SDrr,
        ins.I_CVTSI642SSrr: ins.I_VCVTSI642SSrr,
        ins.I_CVTSI642SDrr: ins.I_VCVTSI642SDrr,
    }
)

# Folded scalar integer conversions. Selection gives VEX forms an arbitrary
# upper-lane source directly; the legacy forms only have the memory input.
INT_TO_FP_MEMORY_FORMS: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_CVTSI2SSrr: ins.I_CVTSI2SSrm,
        ins.I_CVTSI2SDrr: ins.I_CVTSI2SDrm,
        ins.I_CVTSI642SSrr: ins.I_CVTSI642SSrm,
        ins.I_CVTSI642SDrr: ins.I_CVTSI642SDrm,
    }
)
VEX_INT_MEMORY_CONVERSIONS: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_CVTSI2SSrm: ins.I_VCVTSI2SSrm,
        ins.I_CVTSI2SDrm: ins.I_VCVTSI2SDrm,
        ins.I_CVTSI642SSrm: ins.I_VCVTSI642SSrm,
        ins.I_CVTSI642SDrm: ins.I_VCVTSI642SDrm,
    }
)

# The same for floating-point sources, which supply the upper lanes themselves.
VEX_FP_UNARY: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_SQRTSSr: ins.I_VSQRTSSr,
        ins.I_SQRTSDr: ins.I_VSQRTSDr,
        ins.I_CVTSS2SDrr: ins.I_VCVTSS2SDrr,
        ins.I_CVTSD2SSrr: ins.I_VCVTSD2SSrr,
        ins.I_ROUNDSSri: ins.I_VROUNDSSri,
        ins.I_ROUNDSDri: ins.I_VROUNDSDri,
    }
)

# The rounding immediate of SSE4.1's `round*` for each LLVM intrinsic, as
# LLVM's x86 lowering of FFLOOR, FCEIL, FTRUNC, FRINT, FNEARBYINT and
# FROUNDEVEN sets it: bits 1:0 the direction (0 nearest even, 1 down, 2 up,
# 3 toward zero), bit 2 the direction of MXCSR instead, bit 3 no precision
# exception. `rint` may raise it, `nearbyint` not.
ROUNDING_IMMEDIATES: frozendict[str, int] = frozendict(
    {
        "roundeven": 0x8,
        "floor": 0x9,
        "ceil": 0xA,
        "trunc": 0xB,
        "rint": 0x4,
        "nearbyint": 0xC,
    }
)

# Instructions that compute the same with their two register operands
# swapped and whose result, where they have one (not `test`), is tied to the
# first, so that allocation may swap them for the tie (x86/mutate.py); the
# operands sit at the same positions in all of them. The scalar
# floating-point ones leave the upper lanes of their first operand in the
# result, which differ after the swap; instruction selection uses them only
# for scalar values, whose upper lanes nothing reads. Which of two NaN
# operands comes out changes too, which LLVM leaves unspecified. The packed
# ones are integer addition, saturating addition, multiplication, averages,
# sums of differences, equality, minimum and maximum, bitwise logic, and
# floating-point addition and multiplication; floating-point minimum and
# maximum are not among them, as of a NaN or two zeros they return the
# second operand.
NATURALLY_COMMUTATIVE: frozenset[MIOperationName] = frozenset(
    {
        ins.I_ADD8rr,
        ins.I_ADD16rr,
        ins.I_ADD32rr,
        ins.I_ADD64rr,
        ins.I_AND8rr,
        ins.I_AND16rr,
        ins.I_AND32rr,
        ins.I_AND64rr,
        ins.I_OR8rr,
        ins.I_OR16rr,
        ins.I_OR32rr,
        ins.I_OR64rr,
        ins.I_XOR8rr,
        ins.I_XOR16rr,
        ins.I_XOR32rr,
        ins.I_XOR64rr,
        ins.I_TEST8rr,
        ins.I_TEST16rr,
        ins.I_TEST32rr,
        ins.I_TEST64rr,
        ins.I_IMUL16rr,
        ins.I_IMUL32rr,
        ins.I_IMUL64rr,
        ins.I_ADDSSrr,
        ins.I_ADDSDrr,
        ins.I_MULSSrr,
        ins.I_MULSDrr,
        ins.I_PADDBrr,
        ins.I_PADDWrr,
        ins.I_PADDDrr,
        ins.I_PADDQrr,
        ins.I_PADDSBrr,
        ins.I_PADDSWrr,
        ins.I_PADDUSBrr,
        ins.I_PADDUSWrr,
        ins.I_PANDrr,
        ins.I_PORrr,
        ins.I_PXORrr,
        ins.I_PMULLWrr,
        ins.I_PMULLDrr,
        ins.I_PMULHWrr,
        ins.I_PMULHUWrr,
        ins.I_PMULUDQrr,
        ins.I_PMULDQrr,
        ins.I_PMADDWDrr,
        ins.I_PAVGBrr,
        ins.I_PAVGWrr,
        ins.I_PSADBWrr,
        ins.I_PCMPEQBrr,
        ins.I_PCMPEQWrr,
        ins.I_PCMPEQDrr,
        ins.I_PCMPEQQrr,
        ins.I_PMAXSBrr,
        ins.I_PMAXSWrr,
        ins.I_PMAXSDrr,
        ins.I_PMAXUBrr,
        ins.I_PMAXUWrr,
        ins.I_PMAXUDrr,
        ins.I_PMINSBrr,
        ins.I_PMINSWrr,
        ins.I_PMINSDrr,
        ins.I_PMINUBrr,
        ins.I_PMINUWrr,
        ins.I_PMINUDrr,
        ins.I_ADDPSrr,
        ins.I_ADDPDrr,
        ins.I_MULPSrr,
        ins.I_MULPDrr,
        ins.I_ANDPSrr,
        ins.I_ANDPDrr,
        ins.I_ORPSrr,
        ins.I_ORPDrr,
        ins.I_XORPSrr,
        ins.I_XORPDrr,
    }
)

# Every instruction that computes the same with its two register operands
# swapped, for CSE (x86/cse.py): those above and their VEX forms, which have
# no tie for allocation to swap, at 128 and 256 bits.
COMMUTATIVE: frozenset[MIOperationName] = NATURALLY_COMMUTATIVE | frozenset(
    {
        ins.I_VPADDBrr,
        ins.I_VPADDWrr,
        ins.I_VPADDDrr,
        ins.I_VPADDQrr,
        ins.I_VPADDSBrr,
        ins.I_VPADDSWrr,
        ins.I_VPADDUSBrr,
        ins.I_VPADDUSWrr,
        ins.I_VPANDrr,
        ins.I_VPORrr,
        ins.I_VPXORrr,
        ins.I_VPMULLWrr,
        ins.I_VPMULLDrr,
        ins.I_VPMULHWrr,
        ins.I_VPMULHUWrr,
        ins.I_VPMULUDQrr,
        ins.I_VPMULDQrr,
        ins.I_VPMADDWDrr,
        ins.I_VPAVGBrr,
        ins.I_VPAVGWrr,
        ins.I_VPSADBWrr,
        ins.I_VPCMPEQBrr,
        ins.I_VPCMPEQWrr,
        ins.I_VPCMPEQDrr,
        ins.I_VPCMPEQQrr,
        ins.I_VPMAXSBrr,
        ins.I_VPMAXSWrr,
        ins.I_VPMAXSDrr,
        ins.I_VPMAXUBrr,
        ins.I_VPMAXUWrr,
        ins.I_VPMAXUDrr,
        ins.I_VPMINSBrr,
        ins.I_VPMINSWrr,
        ins.I_VPMINSDrr,
        ins.I_VPMINUBrr,
        ins.I_VPMINUWrr,
        ins.I_VPMINUDrr,
        ins.I_VADDPSrr,
        ins.I_VADDPDrr,
        ins.I_VMULPSrr,
        ins.I_VMULPDrr,
        ins.I_VANDPSrr,
        ins.I_VANDPDrr,
        ins.I_VORPSrr,
        ins.I_VORPDrr,
        ins.I_VXORPSrr,
        ins.I_VXORPDrr,
        ins.I_VADDSSrr,
        ins.I_VADDSDrr,
        ins.I_VMULSSrr,
        ins.I_VMULSDrr,
        ins.I_VPADDBYrr,
        ins.I_VPADDWYrr,
        ins.I_VPADDDYrr,
        ins.I_VPADDQYrr,
        ins.I_VPADDSBYrr,
        ins.I_VPADDSWYrr,
        ins.I_VPADDUSBYrr,
        ins.I_VPADDUSWYrr,
        ins.I_VPANDYrr,
        ins.I_VPORYrr,
        ins.I_VPXORYrr,
        ins.I_VPMULLWYrr,
        ins.I_VPMULLDYrr,
        ins.I_VPMULHWYrr,
        ins.I_VPMULHUWYrr,
        ins.I_VPMULUDQYrr,
        ins.I_VPMULDQYrr,
        ins.I_VPMADDWDYrr,
        ins.I_VPAVGBYrr,
        ins.I_VPAVGWYrr,
        ins.I_VPSADBWYrr,
        ins.I_VPCMPEQBYrr,
        ins.I_VPCMPEQWYrr,
        ins.I_VPCMPEQDYrr,
        ins.I_VPCMPEQQYrr,
        ins.I_VPMAXSBYrr,
        ins.I_VPMAXSWYrr,
        ins.I_VPMAXSDYrr,
        ins.I_VPMAXUBYrr,
        ins.I_VPMAXUWYrr,
        ins.I_VPMAXUDYrr,
        ins.I_VPMINSBYrr,
        ins.I_VPMINSWYrr,
        ins.I_VPMINSDYrr,
        ins.I_VPMINUBYrr,
        ins.I_VPMINUWYrr,
        ins.I_VPMINUDYrr,
        ins.I_VADDPSYrr,
        ins.I_VADDPDYrr,
        ins.I_VMULPSYrr,
        ins.I_VMULPDYrr,
        ins.I_VANDPSYrr,
        ins.I_VANDPDYrr,
        ins.I_VORPSYrr,
        ins.I_VORPDYrr,
        ins.I_VXORPSYrr,
        ins.I_VXORPDYrr,
    }
)

# Instructions whose operands swap as those above, but with the flags users'
# conditions mirrored or a cmov's condition negated (x86/mutate.py).
COMPARISONS: frozenset[MIOperationName] = frozenset(
    {ins.I_CMP8rr, ins.I_CMP16rr, ins.I_CMP32rr, ins.I_CMP64rr}
)
CONDITIONAL_MOVES: frozenset[MIOperationName] = frozenset(
    {ins.I_CMOV16rr, ins.I_CMOV32rr, ins.I_CMOV64rr}
)

# Packed arithmetic and bitwise operations and the form reading the second
# operand from memory, 16 bytes of it (x86/isel/_isel_vectors.py).
PACKED_MEMORY_FORMS: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        ins.I_VPSLLVDrr: ins.I_VPSLLVDrm,
        ins.I_VPSLLVQrr: ins.I_VPSLLVQrm,
        ins.I_VPSRLVDrr: ins.I_VPSRLVDrm,
        ins.I_VPSRLVQrr: ins.I_VPSRLVQrm,
        ins.I_VPSRAVDrr: ins.I_VPSRAVDrm,
        ins.I_ADDPSrr: ins.I_ADDPSrm,
        ins.I_ADDPDrr: ins.I_ADDPDrm,
        ins.I_SUBPSrr: ins.I_SUBPSrm,
        ins.I_SUBPDrr: ins.I_SUBPDrm,
        ins.I_MULPSrr: ins.I_MULPSrm,
        ins.I_MULPDrr: ins.I_MULPDrm,
        ins.I_DIVPSrr: ins.I_DIVPSrm,
        ins.I_DIVPDrr: ins.I_DIVPDrm,
        ins.I_MINPSrr: ins.I_MINPSrm,
        ins.I_MINPDrr: ins.I_MINPDrm,
        ins.I_MAXPSrr: ins.I_MAXPSrm,
        ins.I_MAXPDrr: ins.I_MAXPDrm,
        ins.I_ANDPSrr: ins.I_ANDPSrm,
        ins.I_ORPSrr: ins.I_ORPSrm,
        ins.I_XORPSrr: ins.I_XORPSrm,
        ins.I_PADDBrr: ins.I_PADDBrm,
        ins.I_PADDWrr: ins.I_PADDWrm,
        ins.I_PADDDrr: ins.I_PADDDrm,
        ins.I_PADDQrr: ins.I_PADDQrm,
        ins.I_PADDSBrr: ins.I_PADDSBrm,
        ins.I_PADDSWrr: ins.I_PADDSWrm,
        ins.I_PADDUSBrr: ins.I_PADDUSBrm,
        ins.I_PADDUSWrr: ins.I_PADDUSWrm,
        ins.I_PSUBBrr: ins.I_PSUBBrm,
        ins.I_PSUBWrr: ins.I_PSUBWrm,
        ins.I_PSUBDrr: ins.I_PSUBDrm,
        ins.I_PSUBQrr: ins.I_PSUBQrm,
        ins.I_PSUBSBrr: ins.I_PSUBSBrm,
        ins.I_PSUBSWrr: ins.I_PSUBSWrm,
        ins.I_PSUBUSBrr: ins.I_PSUBUSBrm,
        ins.I_PSUBUSWrr: ins.I_PSUBUSWrm,
        ins.I_PMULLWrr: ins.I_PMULLWrm,
        # Read constants from the pool where placement leaves them next to their
        # only reader (`fold_constant_loads()`).
        ins.I_PMULHWrr: ins.I_PMULHWrm,
        ins.I_PMULHUWrr: ins.I_PMULHUWrm,
        ins.I_PMULUDQrr: ins.I_PMULUDQrm,
        ins.I_PMULLDrr: ins.I_PMULLDrm,
        ins.I_VPMULLQZ128rr: ins.I_VPMULLQZ128rm,
        ins.I_VPROLVDZ128rr: ins.I_VPROLVDZ128rm,
        ins.I_VPROLVQZ128rr: ins.I_VPROLVQZ128rm,
        ins.I_VPRORVDZ128rr: ins.I_VPRORVDZ128rm,
        ins.I_VPRORVQZ128rr: ins.I_VPRORVQZ128rm,
        ins.I_PMADDWDrr: ins.I_PMADDWDrm,
        ins.I_PMULDQrr: ins.I_PMULDQrm,
        ins.I_PCMPEQBrr: ins.I_PCMPEQBrm,
        ins.I_PCMPEQWrr: ins.I_PCMPEQWrm,
        ins.I_PCMPEQDrr: ins.I_PCMPEQDrm,
        ins.I_PCMPEQQrr: ins.I_PCMPEQQrm,
        ins.I_PCMPGTBrr: ins.I_PCMPGTBrm,
        ins.I_PCMPGTWrr: ins.I_PCMPGTWrm,
        ins.I_PCMPGTDrr: ins.I_PCMPGTDrm,
        ins.I_PCMPGTQrr: ins.I_PCMPGTQrm,
        ins.I_ANDNPSrr: ins.I_ANDNPSrm,
        ins.I_PSHUFBrr: ins.I_PSHUFBrm,
    }
)


def _fma_forms() -> dict[
    tuple[str, bool, bool], tuple[MIOperationName, MIOperationName, MIOperationName]
]:
    """Forms by precision, product sign and addend sign.

    Return register 213, memory-addend 213 and memory-factor 132 forms.
    Negating the product selects FNMADD; negating the addend selects FMSUB;
    negating both selects FNMSUB. All preserve the original rounding tree.
    """
    result = {}
    for precision in ("SS", "SD", "PS", "PD"):
        for negative_product in (False, True):
            for negative_addend in (False, True):
                stem = "VFN" if negative_product else "VF"
                stem += "MSUB" if negative_addend else "MADD"
                register = getattr(ins, f"I_{stem}213{precision}r")
                addend = getattr(ins, f"I_{stem}213{precision}m")
                factor = getattr(ins, f"I_{stem}132{precision}m")
                assert isinstance(register, MIOperationName)
                assert isinstance(addend, MIOperationName)
                assert isinstance(factor, MIOperationName)
                result[precision, negative_product, negative_addend] = (
                    register,
                    addend,
                    factor,
                )
    return result


FMA_FORMS = frozendict(_fma_forms())

# Scalar and integer register forms and the form reading the second operand
# from memory.
_SECOND_OPERAND_MEMORY_FORMS: list[
    tuple[MIOperationName | None, MIOperationName | None]
] = [
    (ins.I_ADDSSrr, ins.I_ADDSSrm),
    (ins.I_ADDSDrr, ins.I_ADDSDrm),
    (ins.I_SUBSSrr, ins.I_SUBSSrm),
    (ins.I_SUBSDrr, ins.I_SUBSDrm),
    (ins.I_MULSSrr, ins.I_MULSSrm),
    (ins.I_MULSDrr, ins.I_MULSDrm),
    (ins.I_DIVSSrr, ins.I_DIVSSrm),
    (ins.I_DIVSDrr, ins.I_DIVSDrm),
    (ins.I_UCOMISSrr, ins.I_UCOMISSrm),
    (ins.I_UCOMISDrr, ins.I_UCOMISDrm),
    (ins.I_ADD32rr, ins.I_ADD32rm),
    (ins.I_ADD64rr, ins.I_ADD64rm),
    (ins.I_SUB32rr, ins.I_SUB32rm),
    (ins.I_SUB64rr, ins.I_SUB64rm),
    (ins.I_AND32rr, ins.I_AND32rm),
    (ins.I_AND64rr, ins.I_AND64rm),
    (ins.I_OR32rr, ins.I_OR32rm),
    (ins.I_OR64rr, ins.I_OR64rm),
    (ins.I_XOR32rr, ins.I_XOR32rm),
    (ins.I_XOR64rr, ins.I_XOR64rm),
    (ins.I_IMUL32rr, ins.I_IMUL32rm),
    (ins.I_IMUL64rr, ins.I_IMUL64rm),
    (ins.I_CMP32rr, ins.I_CMP32rm),
    (ins.I_CMP64rr, ins.I_CMP64rm),
]

# Comparisons with an immediate and the form comparing memory instead of the
# register (src1); the immediate carries over.
_FIRST_OPERAND_MEMORY_FORMS: list[tuple[MIOperationName, MIOperationName]] = [
    (ins.I_CMP8ri, ins.I_CMP8mi),
    (ins.I_CMP16ri, ins.I_CMP16mi),
    (ins.I_CMP32ri, ins.I_CMP32mi),
    (ins.I_CMP64ri32, ins.I_CMP64mi32),
    (ins.I_TEST8ri, ins.I_TEST8mi),
    (ins.I_TEST16ri, ins.I_TEST16mi),
    (ins.I_TEST32ri, ins.I_TEST32mi),
    (ins.I_TEST64ri32, ins.I_TEST64mi32),
]

# The `231` multiply-adds and their form reading src3 from memory.
_FMA_231_MEMORY_FORMS: frozendict[MIOperationName, MIOperationName] = frozendict(
    {
        getattr(ins, f"I_{register.name.replace('213', '231')}"): getattr(
            ins, f"I_{addend.name.replace('213', '231')}"
        )
        for register, addend, _factor in FMA_FORMS.values()
    }
)


def _reload_folds() -> dict[
    tuple[MIOperationName, str], tuple[MIOperationName, dict[str, str]]
]:
    """RELOAD_FOLDS, gathered from the register/memory form pairs."""
    pairs = _SECOND_OPERAND_MEMORY_FORMS + list(PACKED_MEMORY_FORMS.items())
    # The VEX forms of all but the integer operations.
    pairs += [
        (VEX_SAME_INPUTS.get(register), VEX_SAME_INPUTS.get(memory))
        for register, memory in pairs
        if register is not None and memory is not None
    ]
    # The VEX and 256-bit forms of the packed ones, by name.
    for register, memory in PACKED_MEMORY_FORMS.items():
        pairs += [
            (_named_form(register, wide), _named_form(memory, wide))
            for wide in (False, True)
        ]
    folds: dict[tuple[MIOperationName, str], tuple[MIOperationName, dict[str, str]]]
    folds = {
        (register, "src2"): (memory, {})
        for register, memory in pairs
        if register is not None and memory is not None
    }
    folds.update(
        ((register, "src1"), (memory, {}))
        for register, memory in _FIRST_OPERAND_MEMORY_FORMS
    )
    # Multiply-adds read their addend or a multiplicand from memory. The 213
    # form multiplies src1 and src2, the 231 form src2 and src3; the 132 form
    # multiplies src1 with memory and adds src2.
    fma = [
        forms
        for forms in FMA_FORMS.values()
        for forms in (forms, tuple(_named_form(op, True) for op in forms))
    ]
    for register, addend, factor in fma:
        if register is None or addend is None or factor is None:
            continue
        folds[register, "src3"] = (addend, {})
        folds[register, "src2"] = (factor, {"src2": "src3"})
    for register, memory in _FMA_231_MEMORY_FORMS.items():
        for reg, mem in (
            (register, memory),
            (_named_form(register, True), _named_form(memory, True)),
        ):
            if reg is not None and mem is not None:
                folds[reg, "src3"] = (mem, {})
                folds[reg, "src2"] = (mem, {"src2": "src3"})
    return folds


def _named_form(op: MIOperationName | None, wide: bool) -> MIOperationName | None:
    """The VEX form of a 128-bit instruction, or with `wide` its 256-bit form
    (a `Y` before the operand kinds, `Z256` for `Z128` in an EVEX one),
    where one exists."""
    if op is None:
        return None
    name = op.name
    stem = name.rstrip("rmi")
    form = name[len(stem) :]
    if stem.endswith("Z128"):
        stem = stem[:-4] + ("Z256" if wide else "Z128")
        found = getattr(ins, f"I_{stem}{form}", None)
        return found if isinstance(found, MIOperationName) else None
    if not stem.startswith("V"):
        stem = "V" + stem
    found = getattr(ins, f"I_{stem}{'Y' if wide else ''}{form}", None)
    return found if isinstance(found, MIOperationName) else None


def _fma_swapped_factors() -> frozenset[MIOperationName]:
    """213 forms can swap their two register multiplicands, including when
    their addend is in memory. Include packed XMM and YMM forms alike."""
    return frozenset(
        form
        for register, addend, _factor in FMA_FORMS.values()
        for base in (register, addend)
        for wide in (False, True)
        if (form := _named_form(base, wide)) is not None
    )


def _fma_commuted() -> dict[MIOperationName, MIOperationName]:
    """Retie register 213/231 or memory 132/231 to the addend/factor.

    Register forms swap src1/src3; memory forms swap src1/src2, keeping the
    address and its state operand in place. Derive widths from FMA_FORMS.
    """
    result: dict[MIOperationName, MIOperationName] = {}
    for register, _addend, factor in FMA_FORMS.values():
        for base in (register, factor):
            other_name = base.name.replace("213", "231").replace("132", "231")
            other = getattr(ins, f"I_{other_name}")
            assert isinstance(other, MIOperationName)
            for wide in (False, True):
                left, right = _named_form(base, wide), _named_form(other, wide)
                if left is not None and right is not None:
                    result[left], result[right] = right, left
    return result


FMA_SWAPPED_FACTORS = _fma_swapped_factors()
FMA_COMMUTED = frozendict(_fma_commuted())


# Instructions whose register operand, by name, can read a stack slot instead
# (the allocator folding a reload, x86/mutate.py:fold_reload()): the memory
# form, and which operand of the register form each of its other register
# operands takes, where the name differs.
RELOAD_FOLDS = frozendict(_reload_folds())


# Plain moves between a register and memory (x86/stack_ssa.py).
MOVE_STORES: frozenset[MIOperationName] = frozenset(
    {
        I_MOV8mr,
        I_MOV16mr,
        I_MOV32mr,
        I_MOV64mr,
        I_MOVSSmr,
        I_MOVSDmr,
        I_MOVUPSmr,
        I_MOVAPSmr,
        I_MOVUPDmr,
        I_MOVAPDmr,
        I_MOVDQUmr,
        I_MOVDQAmr,
        I_VMOVSSmr,
        I_VMOVSDmr,
        I_VMOVUPSmr,
        I_VMOVUPSYmr,
        I_VMOVAPSmr,
        I_VMOVAPSYmr,
        I_VMOVUPDmr,
        I_VMOVUPDYmr,
        I_VMOVAPDmr,
        I_VMOVAPDYmr,
        I_VMOVDQUmr,
        I_VMOVDQUYmr,
        I_VMOVDQAmr,
        I_VMOVDQAYmr,
    }
)

MOVE_LOADS: frozenset[MIOperationName] = frozenset(
    {
        I_MOV8rm,
        I_MOV16rm,
        I_MOV32rm,
        I_MOV64rm,
        I_MOVSSrm,
        I_MOVSDrm,
        I_MOVUPSrm,
        I_MOVAPSrm,
        I_MOVUPDrm,
        I_MOVAPDrm,
        I_MOVDQUrm,
        I_MOVDQArm,
        I_VMOVSSrm,
        I_VMOVSDrm,
        I_VMOVUPSrm,
        I_VMOVUPSYrm,
        I_VMOVAPSrm,
        I_VMOVAPSYrm,
        I_VMOVUPDrm,
        I_VMOVUPDYrm,
        I_VMOVAPDrm,
        I_VMOVAPDYrm,
        I_VMOVDQUrm,
        I_VMOVDQUYrm,
        I_VMOVDQArm,
        I_VMOVDQAYrm,
    }
)

# Ordinary stores overwrite every byte they address and nothing else.
# Other writes may keep some old contents (masked and conditional writes)
# or read them (read-modify-write).
FULL_STORES: frozenset[MIOperationName] = MOVE_STORES | {
    I_MOV8mi,
    I_MOV16mi,
    I_MOV32mi,
    I_MOV64mi32,
}
