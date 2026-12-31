"""Approximate AArch64 instruction latencies, in cycles, for critical path
estimates.

`instruction_latency(operation)` gives the cycles from an operation's
inputs to its results, as the Neoverse V2 scheduling model of LLVM
(AArch64SchedNeoverseV2.td) has them, for a pass that compares
dependence chains, as x86/latency.py does for x86. The table is built
once from the opcode families of that model; queries look the opcode up
and read operands only where the model does: a shifted-register operation
is cheap without shift or, for arithmetic, with LSL by at most 4; EXTR of
one register twice is a rotate; a zero MOVZ, MOVI or MOVID is an idiom
without latency. doc/aarch64_isel.md, "Latencies", has the table and what
it leaves out.

Operations that emit no code take 0, anything the table does not know 1.
"""

from __future__ import annotations

import re
from collections.abc import Mapping

from ir.frozendict_compat import frozendict
from ir.ir import Operation, OperationName
from mir.mioperation import MIOperationName, is_mi_operation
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
# expressions. Stores, branches, barriers and prefetches have no result a
# chain waits for and take the default.
_FAMILIES: tuple[tuple[str, int], ...] = (
    # Loads: of an H, S, D or Q register 6, LDPSW 5, others 4. Atomics are
    # not in the model; they count as loads.
    (r"LD(R|UR|P)[HSDQ](ui|i|roW|roX|pre|post)", FLOAT_LOAD_LATENCY),
    (r"LDPSW.*", 5),
    (r"LD(R|UR|P|AR|APR).*", LOAD_LATENCY),
    (r"(CAS|SWP|LD(ADD|CLR|SET|EOR|SMAX|SMIN|UMAX|UMIN)).*", LOAD_LATENCY),
    # Integer multiplication, division, CRC, EXTR (its rotate idiom is 1).
    (r"(MADD|MSUB)[WX]rrr|[SU]MADDLrrr", 2),
    (r"[SU]MULHrr", 3),
    (r"[SU]DIVWr", 12),
    (r"[SU]DIVXr", 20),
    (r"CRC32.*", 2),
    (r"EXTR[WX]rri", 3),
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
    (r"MULv.*", 4),
    (r"[SU]?(ADD|MIN|MAX)Vv(4i16|4i32)v", 3),
    (r"[SU]?(ADD|MIN|MAX)Vv(8i8|8i16)v", 5),
    (r"[SU]?(ADD|MIN|MAX)Vv16i8v", 6),
    (r"DUPv.*gpr", 3),
    (r"INSvi.*gpr.*", 5),
    # Everything else on V registers.
    (r".*v\d+[if]\d+.*|.*v\d+[bdsh].*|MOVID|DUPi.*|UMOVvi.*|INSvi.*", 2),
    (r"FCM(EQ|GE|GT)64", 2),
)

# Shifted-register forms; logical ones are cheap only without shift.
_ARITHMETIC_SHIFTED = r"(ADD|SUB)S?[WX]rs"
_LOGICAL_SHIFTED = r"(AND|ORR|EOR|ORN|BIC|EON)S?[WX]rs"
_ZERO_IDIOMS = (i.I_MOVZWi, i.I_MOVZXi, i.I_MOVID, i.I_MOVIv2d_ns)
_LSL = 0


def _family_latencies() -> Mapping[OperationName, int]:
    table: dict[OperationName, int] = {}
    for name in vars(i).values():
        if not isinstance(name, MIOperationName):
            continue
        for pattern, latency in _FAMILIES:
            if re.fullmatch(pattern, name.name):
                table[name] = latency
                break
    table.update(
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
    return frozendict(table)


def _shifted(pattern: str) -> frozenset[OperationName]:
    return frozenset(
        name
        for name in vars(i).values()
        if isinstance(name, MIOperationName) and re.fullmatch(pattern, name.name)
    )


_LATENCIES = _family_latencies()
_ARITHMETIC = _shifted(_ARITHMETIC_SHIFTED)
_LOGICAL = _shifted(_LOGICAL_SHIFTED)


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
    if name in _ARITHMETIC or name in _LOGICAL:
        shift: int = getattr(operation.properties, "shift")  # noqa: B009
        amount = shift & 63
        cheap = amount == 0 or (
            name in _ARITHMETIC and shift >> 6 == _LSL and amount <= 4
        )
        return 1 if cheap else 2
    if name in (MOVi32imm, MOVi64imm):
        # Each MOVK waits for the move before it.
        return move_immediate_length(operation)
    if name in _ZERO_IDIOMS:
        props = operation.properties
        immediate = getattr(props, "imm", getattr(props, "imm8", None))
        if immediate == 0:
            return 0
    if name in (i.I_EXTRWrri, i.I_EXTRXrri) and _same_register(operation):
        return 1
    return _LATENCIES.get(name, 1)
