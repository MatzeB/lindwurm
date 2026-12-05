"""Approximate instruction latencies, in cycles, for critical path estimates.

`instruction_latency()` stands in for LLVM's TargetSchedModel::
computeInstrLatency() where a pass compares dependence chains, such as cmov
conversion (doc/x86_cmov_conversion.md). It is a short table by instruction
kind in the spirit of the Skylake and Alder Lake P scheduling models, not
those models themselves: a load adds 5 cycles (their `LoadLatency`), integer
multiplication takes 3, floating-point arithmetic 4, division and square root
over 10, and everything else 1. Operations that emit no code take 0.

The family rules are expanded into opcode-keyed tables by
x86/llvmtables/instruction_groups.py; queries do not parse opcode names.
MISPREDICTION_PENALTY is those models' `MispredictPenalty`.
"""

from __future__ import annotations

from ir.ir import Operation
from mir.mioperation import is_mi_operation
from mir.traits import NO_CODE

from .division import GUARDED_DIVISIONS
from .gen.instructions import INSTRUCTION_LATENCIES, LATENCY_SCALAR_MOVES
from .traits import MAY_LOAD

MISPREDICTION_PENALTY = 14
LOAD_LATENCY = 5


def instruction_latency(operation: Operation) -> int:
    """Cycles from the operation's inputs to its results."""
    if not is_mi_operation(operation) or operation.has_trait(NO_CODE):
        return 0
    name = operation.name
    if name in LATENCY_SCALAR_MOVES and operation.has_trait(MAY_LOAD):
        # A plain load, or a load with extension.
        return LOAD_LATENCY
    # The hand-defined guarded DIV pseudos keep the native DIV estimate.
    latency = 25 if name in GUARDED_DIVISIONS else INSTRUCTION_LATENCIES.get(name, 1)
    if operation.has_trait(MAY_LOAD):
        latency += LOAD_LATENCY
    return latency
