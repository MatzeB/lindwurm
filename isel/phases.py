"""Cumulative guarantees of generic MIR, from transfer through selection.

The pipeline starts tracking at transfer. Standalone passes leave unknown
history alone. Each legalizer checks the previous milestone on entry,
including on the path that has no work to do.
"""

from __future__ import annotations

from enum import Enum
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from mir.mifunction import MIFunction


class GenericPhase(Enum):
    TRANSFERRED = "llvm2mir"
    AGGREGATES_SPLIT = "split_aggregates"
    VECTOR_PIECES = "legalize_x86_vectors"
    WIDE_INTEGERS_LOWERED = "lower_wide_integers"
    SCALAR_CARRIERS = "legalize_scalar_types"

    def includes(self, phase: GenericPhase) -> bool:
        return _PHASES.index(self) >= _PHASES.index(phase)

    def require(self, function: MIFunction, before: str) -> None:
        actual = function.generic_phase
        if actual is not None and actual is not self:
            raise ValueError(
                f"@{function.name}: {before} in phase {actual.name} requires "
                f"phase {self.name} established by {self.value}"
            )

    def enter(self, function: MIFunction) -> None:
        """Check order before mutation. A failed pass aborts compilation."""
        if function.generic_phase is None or function.generic_phase is self:
            return
        assert self is not GenericPhase.TRANSFERRED
        previous = _PHASES[_PHASES.index(self) - 1]
        previous.require(function, self.value)
        function.generic_phase = self


_PHASES = tuple(GenericPhase)
PHASE_BY_PASS = {phase.value: phase for phase in GenericPhase}
