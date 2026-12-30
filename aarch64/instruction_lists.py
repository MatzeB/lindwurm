"""AArch64 instruction lists, sets and maps, each with what it says.

LLVM's operand tables say what an instruction reads and writes; what passes
need beyond that — which transfer has which width and addressing forms,
which forms pair or write their base back, which instructions are pure,
which set flags — is collected here, as LLVM keeps it in AArch64InstrInfo.
Where one list is part of another, it is derived from it. Maps from generic
operations to instructions are selection rules and stay with the selection
(aarch64/select.py).

## Transfers

`Forms` names the four addressing forms of an integer transfer: base plus
scaled unsigned immediate, base plus unscaled signed byte displacement,
base plus W or X index. `LOADS` and `STORES` hold them by width in bits,
`SIGNED_LOADS` by width in memory and in the register. `WRITEBACK_FORMS`
maps each base-plus-immediate single and pair to its pre- and post-indexed
form, `POST_INDEXED` collects the latter. `INDEX_SHIFT` gives the shift
assembly prints for a register-indexed form scaled by its width.

`PAIRED` maps a single to the pair that joins two of them, with its
direction and byte width (aarch64/pairs.py); `PLAIN_ACCESS_BYTES` gives the
bytes of the plain base-plus-immediate accesses a pair may be formed
across, and `UNORDERED_LOADS` the loads without ordering in every
addressing form.

## Frame

`FRAME_PUSHES` and `FRAME_POPS` are the write-back forms the prologue and
epilogue move SP with; `FRAME_STORES` gives the bytes of each store that
can write a save slot, `WHOLE_STORES`, `WHOLE_LOADS` and `WHOLE_PAIRS` the
transfers of whole X registers that copy a register to a slot or back
(aarch64/unwind.py).

## Others

`DIVISIONS` and `PURE` (no memory, calls or implicit flags) for placement
and CSE; `FLAG_SETTING_FORMS` maps an instruction to its form that also
sets NZCV; `BIT_TESTS` and `REGISTER_CONDITIONS` are the branches on a
register, with the condition (EQ or NE) each tests.
"""

from __future__ import annotations

import re
from collections.abc import Mapping
from dataclasses import dataclass

from ir.frozendict_compat import frozendict
from ir.ir import OperationName
from mir.mioperation import MIOperationName

from .gen import instructions as i
from .moves import MOVaddr, MOVi32imm, MOVi64imm


@dataclass(frozen=True, slots=True)
class Forms:
    scaled: MIOperationName
    unscaled: MIOperationName
    word: MIOperationName
    double: MIOperationName


LOADS: Mapping[int, Forms] = frozendict(
    {
        8: Forms(i.I_LDRBBui, i.I_LDURBBi, i.I_LDRBBroW, i.I_LDRBBroX),
        16: Forms(i.I_LDRHHui, i.I_LDURHHi, i.I_LDRHHroW, i.I_LDRHHroX),
        32: Forms(i.I_LDRWui, i.I_LDURWi, i.I_LDRWroW, i.I_LDRWroX),
        64: Forms(i.I_LDRXui, i.I_LDURXi, i.I_LDRXroW, i.I_LDRXroX),
    }
)
STORES: Mapping[int, Forms] = frozendict(
    {
        8: Forms(i.I_STRBBui, i.I_STURBBi, i.I_STRBBroW, i.I_STRBBroX),
        16: Forms(i.I_STRHHui, i.I_STURHHi, i.I_STRHHroW, i.I_STRHHroX),
        32: Forms(i.I_STRWui, i.I_STURWi, i.I_STRWroW, i.I_STRWroX),
        64: Forms(i.I_STRXui, i.I_STURXi, i.I_STRXroW, i.I_STRXroX),
    }
)
SIGNED_LOADS: Mapping[tuple[int, int], Forms] = frozendict(
    {
        (8, 32): Forms(i.I_LDRSBWui, i.I_LDURSBWi, i.I_LDRSBWroW, i.I_LDRSBWroX),
        (8, 64): Forms(i.I_LDRSBXui, i.I_LDURSBXi, i.I_LDRSBXroW, i.I_LDRSBXroX),
        (16, 32): Forms(i.I_LDRSHWui, i.I_LDURSHWi, i.I_LDRSHWroW, i.I_LDRSHWroX),
        (16, 64): Forms(i.I_LDRSHXui, i.I_LDURSHXi, i.I_LDRSHXroW, i.I_LDRSHXroX),
        (32, 64): Forms(i.I_LDRSWui, i.I_LDURSWi, i.I_LDRSWroW, i.I_LDRSWroX),
    }
)

# The scaled and unscaled base-plus-immediate forms share the same
# pre/post-indexed variants.
_SINGLE_WRITEBACK = (
    (LOADS[8], i.I_LDRBBpre, i.I_LDRBBpost),
    (LOADS[16], i.I_LDRHHpre, i.I_LDRHHpost),
    (LOADS[32], i.I_LDRWpre, i.I_LDRWpost),
    (LOADS[64], i.I_LDRXpre, i.I_LDRXpost),
    (STORES[8], i.I_STRBBpre, i.I_STRBBpost),
    (STORES[16], i.I_STRHHpre, i.I_STRHHpost),
    (STORES[32], i.I_STRWpre, i.I_STRWpost),
    (STORES[64], i.I_STRXpre, i.I_STRXpost),
    (SIGNED_LOADS[8, 32], i.I_LDRSBWpre, i.I_LDRSBWpost),
    (SIGNED_LOADS[8, 64], i.I_LDRSBXpre, i.I_LDRSBXpost),
    (SIGNED_LOADS[16, 32], i.I_LDRSHWpre, i.I_LDRSHWpost),
    (SIGNED_LOADS[16, 64], i.I_LDRSHXpre, i.I_LDRSHXpost),
    (SIGNED_LOADS[32, 64], i.I_LDRSWpre, i.I_LDRSWpost),
)
WRITEBACK_FORMS: Mapping[OperationName, tuple[MIOperationName, MIOperationName]] = (
    frozendict(
        {
            **{
                name: (pre, post)
                for forms, pre, post in _SINGLE_WRITEBACK
                for name in (forms.scaled, forms.unscaled)
            },
            i.I_LDPXi: (i.I_LDPXpre, i.I_LDPXpost),
            i.I_STPXi: (i.I_STPXpre, i.I_STPXpost),
            i.I_LDPWi: (i.I_LDPWpre, i.I_LDPWpost),
            i.I_LDPSWi: (i.I_LDPSWpre, i.I_LDPSWpost),
            i.I_STPWi: (i.I_STPWpre, i.I_STPWpost),
        }
    )
)
POST_INDEXED = frozenset(post for _, post in WRITEBACK_FORMS.values())

# Assembly prints the shift in bits, the instruction stores one scale bit.
INDEX_SHIFT: Mapping[OperationName, int] = frozendict(
    {
        name: bits.bit_length() - 4
        for bits, forms in (
            *LOADS.items(),
            *STORES.items(),
            *((k[0], v) for k, v in SIGNED_LOADS.items()),
        )
        for name in (forms.word, forms.double)
    }
)

# Single transfer: direction, byte width in memory and matching pair.
PAIRED: Mapping[OperationName, tuple[bool, int, MIOperationName]] = frozendict(
    {
        **{
            name: (True, bits // 8, pair)
            for bits, pair in ((64, i.I_LDPXi), (32, i.I_LDPWi))
            for name in (LOADS[bits].scaled, LOADS[bits].unscaled)
        },
        **dict.fromkeys(
            (SIGNED_LOADS[32, 64].scaled, SIGNED_LOADS[32, 64].unscaled),
            (True, 4, i.I_LDPSWi),
        ),
        **{
            name: (False, bits // 8, pair)
            for bits, pair in ((64, i.I_STPXi), (32, i.I_STPWi))
            for name in (STORES[bits].scaled, STORES[bits].unscaled)
        },
    }
)
# Plain accesses whose address is a base and an immediate: what may lie
# between two paired ones when the base is the same and the bytes differ.
PLAIN_ACCESS_BYTES: Mapping[OperationName, int] = frozendict(
    {
        **{name: size for name, (_, size, _) in PAIRED.items()},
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
        i.I_LDPXi: 16,
        i.I_STPXi: 16,
        i.I_LDPWi: 8,
        i.I_LDPSWi: 8,
        i.I_STPWi: 8,
    }
)
# Loads without ordering of every addressing form: what may lie between
# two paired loads unless volatile or chained in state to one of them.
UNORDERED_LOADS = frozenset(
    name
    for name in vars(i).values()
    if isinstance(name, MIOperationName)
    and re.fullmatch(r"LD(R|UR|P)[A-Z]*(ui|i|roW|roX)", name.name)
)

# Write-back forms the prologue and epilogue move SP with: the base moves
# by the offset, before the access (pre-indexed) or after it
# (post-indexed, which reads the base itself).
FRAME_PUSHES = (i.I_STPXpre, i.I_STRXpre)
FRAME_POPS = (i.I_LDPXpost, i.I_LDRXpost)
FRAME_WRITEBACK = (*FRAME_PUSHES, *FRAME_POPS)
# The bytes each store writes at its address. Stores with a register
# offset go into arrays and never reach a tracked slot. Atomic stores and
# read-modify-writes (STLR, STLUR, CAS, SWP, LDADD and the rest of LSE)
# with SP as base reach only locals, never a save slot, so like stores
# through any other pointer they write no tracked location.
FRAME_STORES: Mapping[OperationName, int] = frozendict(
    {
        i.I_STPXi: 16,
        i.I_STPWi: 8,
        i.I_STPXpre: 16,
        i.I_STRXpre: 8,
        **{
            name: bits // 8
            for bits in (64, 32, 16, 8)
            for name in (STORES[bits].scaled, STORES[bits].unscaled)
        },
    }
)
# Transfers of whole X registers, to a slot and back.
WHOLE_STORES = (STORES[64].scaled, STORES[64].unscaled, i.I_STPXi, *FRAME_PUSHES)
WHOLE_LOADS = (LOADS[64].scaled, LOADS[64].unscaled, i.I_LDPXi, *FRAME_POPS)
WHOLE_PAIRS = (i.I_STPXi, i.I_STPXpre, i.I_LDPXi, i.I_LDPXpost)

DIVISIONS = (i.I_SDIVWr, i.I_SDIVXr, i.I_UDIVWr, i.I_UDIVXr)
# No loads (even invariant ones), stores, calls, or implicit flag traffic.
PURE = frozenset(
    (
        i.I_ADRP,
        MOVaddr,
        MOVi32imm,
        MOVi64imm,
        i.I_ADDWrs,
        i.I_ADDXrs,
        i.I_ADDWrx,
        i.I_ADDXrx,
        i.I_ADDWri,
        i.I_ADDXri,
        i.I_SUBWrs,
        i.I_SUBXrs,
        i.I_SUBWrx,
        i.I_SUBXrx,
        i.I_SUBWri,
        i.I_SUBXri,
        i.I_ANDWrs,
        i.I_ANDXrs,
        i.I_ANDWri,
        i.I_ANDXri,
        i.I_ORRWrs,
        i.I_ORRXrs,
        i.I_ORRWri,
        i.I_ORRXri,
        i.I_EORWrs,
        i.I_EORXrs,
        i.I_EORWri,
        i.I_EORXri,
        i.I_ORNWrs,
        i.I_ORNXrs,
        i.I_BICWrs,
        i.I_BICXrs,
        i.I_EONWrs,
        i.I_EONXrs,
        i.I_UBFMWri,
        i.I_UBFMXri,
        i.I_SBFMWri,
        i.I_SBFMXri,
        i.I_EXTRWrri,
        i.I_EXTRXrri,
        i.I_LSLVWr,
        i.I_LSLVXr,
        i.I_LSRVWr,
        i.I_LSRVXr,
        i.I_ASRVWr,
        i.I_ASRVXr,
        i.I_RORVWr,
        i.I_RORVXr,
        i.I_RBITWr,
        i.I_RBITXr,
        i.I_CLZWr,
        i.I_CLZXr,
        i.I_REV16Wr,
        i.I_REVWr,
        i.I_REVXr,
        i.I_MADDWrrr,
        i.I_MADDXrrr,
        i.I_MSUBWrrr,
        i.I_MSUBXrrr,
        i.I_UMULHrr,
        i.I_SMULHrr,
        i.I_UMADDLrrr,
        i.I_SMADDLrrr,
        *DIVISIONS,
        i.I_MOVNWi,
        i.I_MOVNXi,
        i.I_MOVZWi,
        i.I_MOVZXi,
        i.I_MOVKWi,
        i.I_MOVKXi,
    )
)

FLAG_SETTING_FORMS: Mapping[OperationName, MIOperationName] = frozendict(
    {
        i.I_ADDWri: i.I_ADDSWri,
        i.I_ADDXri: i.I_ADDSXri,
        i.I_ADDWrs: i.I_ADDSWrs,
        i.I_ADDXrs: i.I_ADDSXrs,
        i.I_ADDWrx: i.I_ADDSWrx,
        i.I_ADDXrx: i.I_ADDSXrx,
        i.I_SUBWri: i.I_SUBSWri,
        i.I_SUBXri: i.I_SUBSXri,
        i.I_SUBWrs: i.I_SUBSWrs,
        i.I_SUBXrs: i.I_SUBSXrs,
        i.I_SUBWrx: i.I_SUBSWrx,
        i.I_SUBXrx: i.I_SUBSXrx,
        i.I_ANDWri: i.I_ANDSWri,
        i.I_ANDXri: i.I_ANDSXri,
        i.I_ANDWrs: i.I_ANDSWrs,
        i.I_ANDXrs: i.I_ANDSXrs,
    }
)

# Use EQ and NE for the zero and nonzero forms. Inversion then toggles
# the same bit as it does for Bcc.
BIT_TESTS = (i.I_TBZW, i.I_TBZX, i.I_TBNZW, i.I_TBNZX)
REGISTER_CONDITIONS: Mapping[OperationName, int] = frozendict(
    {
        i.I_CBZW: 0,
        i.I_CBZX: 0,
        i.I_CBNZW: 1,
        i.I_CBNZX: 1,
        i.I_TBZW: 0,
        i.I_TBZX: 0,
        i.I_TBNZW: 1,
        i.I_TBNZX: 1,
    }
)
