"""Approximate AArch64 instruction latencies, in cycles, for critical path
estimates.

`instruction_latency(operation)` gives the cycles from an operation's
inputs to its results, as the Neoverse V2 scheduling model of LLVM
(AArch64SchedNeoverseV2.td) has them, for a pass that compares
dependence chains, as x86/latency.py does for x86. An opcode is matched
against the families of that model on its first query and cached by its
name, so a compile pays only for the opcodes it uses; queries read operands
only where the model does: a shifted-register operation
is cheap without shift or, for arithmetic, with LSL by at most 4; EXTR of
one register twice is a rotate; a zero MOVZ, MOVI or MOVID is an idiom
without latency. doc/aarch64_isel.md, "Latencies", has the table and what
it leaves out.

Operations that emit no code take 0. Every generated instruction belongs
to a family (`family_latency()`, checked by a unit test); pseudos the table
does not name take 1.
"""

from __future__ import annotations

import re
from collections.abc import Mapping
from typing import Protocol, cast

from ir.frozendict_compat import frozendict
from ir.ir import Operation, OperationName
from mir.mioperation import is_mi_operation
from mir.registers import assigned_register
from mir.traits import NO_CODE

from .gen import instructions as i
from .moves import MOVaddr, MOVi32imm, MOVi64imm, move_immediate_length
from .stack import (
    GUARD_DIRECT,
    GUARD_GOT,
    STACK_LOAD,
    STACK_LOAD_D,
    STACK_LOAD_H,
    STACK_LOAD_Q,
    STACK_LOAD_S,
)
from .thread_local import TLS_IE, TLS_LE

LOAD_LATENCY = 4
FLOAT_LOAD_LATENCY = 6

# Opcode families, the first match wins; by name, as the model's regular
# expressions. Every generated instruction belongs to one (a unit test
# checks), so a new opcode needs a decision here rather than taking a
# default unnoticed.
_FAMILIES: tuple[tuple[str, int], ...] = (
    # Loads: of an H, S, D or Q register 6, LDPSW 5, others 4. Atomics are
    # not in the model; they count as loads.
    (r"LD(R|UR|P)[HSDQ](ui|i|roW|roX|pre|post)", FLOAT_LOAD_LATENCY),
    (r"LDPSW.*", 5),
    # One lane loaded into a vector, or into all of its lanes.
    (r"LD1(i|Rv).*", 8),
    (r"LD(R|UR|P|AR|APR).*", LOAD_LATENCY),
    (r"(CAS|SWP|LD(ADD|CLR|SET|EOR|SMAX|SMIN|UMAX|UMIN)).*", LOAD_LATENCY),
    # Integer multiplication, division, CRC, EXTR (its rotate idiom is 1).
    (r"(MADD|MSUB)[WX]rrr|[SU]M(ADD|SUB)Lrrr", 2),
    (r"[SU]MULHrr", 3),
    (r"[SU]DIVWr", 12),
    (r"[SU]DIVXr", 20),
    (r"CRC32.*", 2),
    (r"EXTR[WX]rri", 3),
    # Bit-field insert: the M pipeline, where SBFM and UBFM take 1.
    (r"BFM[WX]ri", 2),
    # An extended register operand of ADD and SUB.
    (r"(ADD|SUB)S?[WX]rx", 2),
    # Scalar floating point.
    (r"FDIVHrr|FSQRTHr", 7),
    (r"FDIVSrr", 10),
    (r"FSQRTSr", 9),
    (r"FDIVDrr", 15),
    (r"FSQRTDr", 16),
    (r"F(N?MADD|N?MSUB)[HSD]rrr", 4),
    (r"F(N?MUL)[HSD]rr", 3),
    (r"FCVT[HSD][HSD]r|FRINT[AIMNPXZ][HSD]r", 3),
    (r"[SU]CVTFU[WX][HSD]ri|FCVT(ZS|ZU|AS)U[WX][HSD]r", 3),
    (r"FMOV[WX][HSD]r", 3),
    (r"F(ADD|SUB|ABS|NEG|MIN|MAX|MINNM|MAXNM|CSEL|CMP|CCMP|MOV)[HSD].*", 2),
    (r"FMOV[HSD][WX]r", 2),
    # NEON: division and square root, multiplication, the accumulating
    # forms, reductions, moves between banks.
    (r"FDIVv2f64", 15),
    (r"FSQRTv2f64", 16),
    (r"F(DIV|SQRT)v.*", 10),
    (r"FML[AS]v.*", 4),
    (r"FMULv.*", 3),
    (r"FCVT[LN]v2i32", 3),
    (r"(FCVTZ[SU]|[SU]CVTF)v(2f32|2f64|1i64)", 3),
    (r"(FCVTZ[SU]|[SU]CVTF)v4f32", 4),
    (r"FRINT[AIMNPXZ]v2f(32|64)", 3),
    (r"FRINT[AIMNPXZ]v4f32", 4),
    (r"F(MAX|MIN)(NM)?Vv4i32v", 4),
    (r"MULv.*|ML[AS]v.*|[SU]ML[AS]Lv.*|[SU]SRAv.*", 4),
    (r"[SU]MULLv.*", 3),
    (r"[SU]?(ADD|MIN|MAX)Vv(4i16|4i32)v", 3),
    (r"[SU]?(ADD|MIN|MAX)Vv(8i8|8i16)v", 5),
    (r"[SU]?(ADD|MIN|MAX)Vv16i8v", 6),
    (r"DUPv.*gpr", 3),
    (r"INSvi.*gpr.*", 5),
    # The other NEON operations: lanes, compares, logic, permutes, moves.
    (
        r"(ABS|ADD|ADDP|AND|BIF|BIT|BSL|CMEQ|CMGE|CMGT|CMHI|CMHS|CMLE|CMLT|CMTST"
        r"|DUP|EOR|EXT|FCMLE|FCMLT"
        r"|FABS|FADD|FCMEQ|FCMGE|FCMGT|FMOV|FNEG|FSUB|INS|MOVI|MVNI|NEG|NOT"
        r"|ORR|RBIT|REV16|REV32|REV64|SHL|SMAX|SMAXP|SMIN|SMINP|SRI|SSHL|SSHLL"
        r"|SSHR|SUB|TBL|TBX|TRN1|TRN2|UMAX|UMAXP|UMIN|UMINP|UMOV|SMOV|UQSUB|USHL"
        r"|USHLL|USHR|UZP1|UZP2|XTN|SHRN|ZIP1|ZIP2|SQADD|SQSUB|UQADD|CNT|UADDLP|CLZ"
        r"|FMAX|FMIN|FMAXNM|FMINNM|FMAXP|FMINP|FMAXNMP|FMINNMP)(v|i\d).*",
        2,
    ),
    (r"MOVID|FCM(EQ|GE|GT)64", 2),
    # Integer operations of one cycle; shifted registers by the operand
    # rule of instruction_latency().
    (r"(ADD|SUB|AND|ORR|EOR|ORN|BIC|EON)S?[WX]r[is]", 1),
    (r"(ADC|SBC)S?[WX]r|(LSL|LSR|ASR|ROR)V[WX]r|(RBIT|CLZ|REV16|REV)[WX]r", 1),
    (r"(CSEL|CSINC|CSINV|CSNEG)[WX]r|CCM[NP][WX][ir]", 1),
    (r"MOV[NZK][WX]i|[SU]BFM[WX]ri|ADRP|XPACI", 1),
    # Without a result a chain waits for: stores, prefetches, branches,
    # barriers.
    (r"ST(R|UR|P|LR|LUR).*|PRF(M|UM).*", 1),
    (r"B|Bcc|BR|RET|CBN?Z[WX]|TBN?Z[WX]|DMB", 1),
)

# Shifted-register forms; logical ones are cheap only without shift.
_ARITHMETIC_SHIFTED = r"(ADD|SUB)S?[WX]rs"
_LOGICAL_SHIFTED = r"(AND|ORR|EOR|ORN|BIC|EON)S?[WX]rs"
_LSL = 0


_PSEUDOS: Mapping[OperationName, int] = frozendict(
    {
        STACK_LOAD: LOAD_LATENCY,
        STACK_LOAD_H: FLOAT_LOAD_LATENCY,
        STACK_LOAD_S: FLOAT_LOAD_LATENCY,
        STACK_LOAD_D: FLOAT_LOAD_LATENCY,
        STACK_LOAD_Q: FLOAT_LOAD_LATENCY,
        # ADRP, then ADD, LDR or LDR LDR.
        MOVaddr: 2,
        TLS_LE: 2,
        TLS_IE: 1 + LOAD_LATENCY,
        GUARD_DIRECT: 1 + LOAD_LATENCY,
        GUARD_GOT: 1 + 2 * LOAD_LATENCY,
    }
)

# How instruction_latency() reads an opcode's operands.
_PLAIN, _ARITHMETIC, _LOGICAL = range(3)
_CACHE: dict[OperationName, tuple[int, int]] = {}


class _Shifted(Protocol):
    shift: int


class _Immediate(Protocol):
    imm: int


class _Immediate8(Protocol):
    imm8: int


def family_latency(opcode: str) -> int | None:
    """The latency of the first family `opcode` belongs to, or None."""
    for pattern, latency in _FAMILIES:
        if re.fullmatch(pattern, opcode):
            return latency
    return None


def _entry(name: OperationName) -> tuple[int, int]:
    entry = _CACHE.get(name)
    if entry is None:
        latency = _PSEUDOS.get(name)
        if latency is None:
            latency = family_latency(name.name) if name.namespace == "aarch64" else None
        kind = (
            _ARITHMETIC
            if re.fullmatch(_ARITHMETIC_SHIFTED, name.name)
            else _LOGICAL
            if re.fullmatch(_LOGICAL_SHIFTED, name.name)
            else _PLAIN
        )
        entry = _CACHE[name] = (1 if latency is None else latency, kind)
    return entry


def _same_register(operation: Operation) -> bool:
    first, second = (operand.value for operand in operation.operands[:2])
    if first is second:
        return True
    register = assigned_register(first)
    return register is not None and register is assigned_register(second)


def instruction_latency(operation: Operation) -> int:
    """Cycles from the operation's inputs to its results."""
    if not is_mi_operation(operation) or operation.has_trait(NO_CODE):
        return 0
    name = operation.name
    latency, kind = _entry(name)
    if kind != _PLAIN:
        shift = cast(_Shifted, operation.properties).shift
        amount = shift & 63
        cheap = amount == 0 or (
            kind == _ARITHMETIC and shift >> 6 == _LSL and amount <= 4
        )
        return 1 if cheap else 2
    if name in (MOVi32imm, MOVi64imm):
        # Each MOVK waits for the move before it.
        return move_immediate_length(operation)
    if (
        name in (i.I_MOVZWi, i.I_MOVZXi)
        and cast(_Immediate, operation.properties).imm == 0
    ):
        return 0
    if (
        name in (i.I_MOVID, i.I_MOVIv2d_ns)
        and cast(_Immediate8, operation.properties).imm8 == 0
    ):
        return 0
    if name in (i.I_EXTRWrri, i.I_EXTRXrri) and _same_register(operation):
        return 1
    # Pseudos of other modules (copies, calls, inline assembly) take 1.
    return latency
