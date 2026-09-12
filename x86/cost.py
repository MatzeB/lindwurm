"""A small, configurable MIR cost model for comparing allocation decisions."""

from __future__ import annotations

from dataclasses import dataclass
from math import isfinite

from ir.ir import Operation
from mir.mioperation import is_mi_operation

from .instructions import I_JMP_1, I_JMP_2, I_JMP_4, I_TAILJMPd64
from .traits import MAY_LOAD, MAY_STORE


@dataclass(slots=True, frozen=True)
class X86CostModel:
    """Base instruction cost plus additive memory-read and memory-write costs.

    Defaults give ordinary instructions 1, loads/stores 2, and instructions with
    both memory traits 3. Direct unconditional jumps and non-machine operations
    (state/frame bookkeeping) cost zero. Traits describe possible effects;
    they do not estimate cache misses, latency, or callee execution time.

    This measures MIR before frame layout and final branch emission. It does
    not distinguish jumps from fallthroughs, so direct jumps are free for now.
    Stack-frame adjustments are not included.
    """

    instruction: float = 1.0
    load: float = 1.0
    store: float = 1.0

    def __post_init__(self) -> None:
        if any(
            not isfinite(cost) or cost < 0
            for cost in (self.instruction, self.load, self.store)
        ):
            raise ValueError("cost model weights must be finite and nonnegative")

    def __call__(self, operation: Operation) -> float:
        if not is_mi_operation(operation) or any(
            operation.name is jump for jump in (I_JMP_1, I_JMP_2, I_JMP_4, I_TAILJMPd64)
        ):
            return 0.0
        return (
            self.instruction
            + self.load * operation.has_trait(MAY_LOAD)
            + self.store * operation.has_trait(MAY_STORE)
        )
