"""Hand-maintained lists of x86 instructions, for what the tablegen tables
do not describe. LLVM keeps the same knowledge in C++ switches of
X86InstrInfo.cpp.
"""

from __future__ import annotations

from mir.mioperation import MIOperationName

from .gen import instructions as ins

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
UNFOLD_COMPARISON: dict[
    MIOperationName, tuple[MIOperationName, MIOperationName, bool]
] = {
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
}

# The same for an instruction updating memory: memory opcode -> (load,
# register operation, store). Only the 32- and 64-bit forms have flag users
# (`_match_read_modify_write()` in x86/isel.py).
UNFOLD_READ_MODIFY_WRITE: dict[
    MIOperationName, tuple[MIOperationName, MIOperationName, MIOperationName]
] = {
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
