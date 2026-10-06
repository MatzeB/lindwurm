"""Approximate instruction latencies, in cycles, for critical path estimates.

`instruction_latency()` stands in for LLVM's TargetSchedModel::
computeInstrLatency() where a pass compares dependence chains, such as cmov
conversion (doc/x86_cmov_conversion.md). It is a short table by instruction
kind in the spirit of the Skylake and Alder Lake P scheduling models, not
those models themselves: a load adds 5 cycles (their `LoadLatency`), integer
multiplication takes 3, floating-point arithmetic 4, division and square root
over 10, and everything else 1. Operations that emit no code take 0.

MISPREDICTION_PENALTY is those models' `MispredictPenalty`.
"""

from __future__ import annotations

from ir.ir import Operation
from mir.mioperation import is_mi_operation
from mir.traits import NO_CODE

from .traits import MAY_LOAD

MISPREDICTION_PENALTY = 14
LOAD_LATENCY = 5

# Latency of the operation itself by mnemonic prefix, longest prefix first.
# A `V` (VEX/EVEX) prefix is ignored.
_PREFIX_LATENCY: tuple[tuple[str, int], ...] = (
    ("SQRTS", 18),
    ("SQRTP", 18),
    ("DIVSS", 11),
    ("DIVPS", 11),
    ("DIVSD", 14),
    ("DIVPD", 14),
    ("IDIV", 25),
    ("DIV", 25),
    ("IMUL", 3),
    ("MULX", 4),
    ("MUL", 4),
    ("PMUL", 5),
    ("ADDS", 4),
    ("ADDP", 4),
    ("SUBS", 4),
    ("SUBP", 4),
    ("MINS", 4),
    ("MINP", 4),
    ("MAXS", 4),
    ("MAXP", 4),
    ("FMADD", 4),
    ("FMSUB", 4),
    ("FNMADD", 4),
    ("FNMSUB", 4),
    ("CVT", 5),
    ("UCOMIS", 3),
    ("COMIS", 3),
    ("POPCNT", 3),
    ("LZCNT", 3),
    ("TZCNT", 3),
    ("BSF", 3),
    ("BSR", 3),
    ("CRC32", 3),
    ("PDEP", 3),
    ("PEXT", 3),
)


def _own_latency(name: str) -> int:
    name = name.removeprefix("V")
    for prefix, latency in _PREFIX_LATENCY:
        if name.startswith(prefix):
            # MULSS/MULSD/MULPS/MULPD are floating-point.
            if prefix == "MUL" and name[3:4] in ("S", "P"):
                return 4
            return latency
    return 1


def instruction_latency(operation: Operation) -> int:
    """Cycles from the operation's inputs to its results."""
    if not is_mi_operation(operation) or operation.has_trait(NO_CODE):
        return 0
    name = operation.name.name
    if name.startswith("MOV") and operation.has_trait(MAY_LOAD):
        # A plain load, or a load with extension.
        return LOAD_LATENCY
    latency = _own_latency(name)
    if operation.has_trait(MAY_LOAD):
        latency += LOAD_LATENCY
    return latency
