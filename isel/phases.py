"""Cumulative guarantees of generic MIR, from transfer through selection.

The pipeline starts tracking at transfer. Standalone passes leave unknown
history alone. Each legalizer checks the previous milestone on entry,
including on the path that has no work to do.

A phase belongs to the pipeline stage that establishes it (`Stage.phase` of
passes/pipeline.py), not to a pass name: the target's pipeline says which
stage that is, and a function compiled by it carries the stages' names for
the messages here (`MIFunction.phase_stages`). Without them a phase goes by
its own description.
"""

from __future__ import annotations

from enum import Enum
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from mir.mifunction import MIFunction


class GenericPhase(Enum):
    # The values describe each phase where no pipeline names its stage.
    TRANSFERRED = "transfer"
    AGGREGATES_SPLIT = "aggregate splitting"
    VECTOR_PIECES = "vector legalization"
    WIDE_INTEGERS_LOWERED = "wide integer lowering"
    SCALAR_CARRIERS = "scalar legalization"

    def includes(self, phase: GenericPhase) -> bool:
        return _PHASES.index(self) >= _PHASES.index(phase)

    def stage(self, function: MIFunction) -> str:
        """The name of the stage that establishes this phase for `function`."""
        stages = function.phase_stages
        if stages is not None and (name := stages.get(self)) is not None:
            return name
        return self.value

    def require(self, function: MIFunction, before: str) -> None:
        actual = function.generic_phase
        if actual is not None and actual is not self:
            raise ValueError(
                f"@{function.name}: {before} in phase {actual.name} requires "
                f"phase {self.name} established by {self.stage(function)}"
            )

    def enter(self, function: MIFunction) -> None:
        """Check order before mutation. A failed pass aborts compilation."""
        if function.generic_phase is None or function.generic_phase is self:
            return
        assert self is not GenericPhase.TRANSFERRED
        previous = _PHASES[_PHASES.index(self) - 1]
        previous.require(function, self.stage(function))
        function.generic_phase = self


_PHASES = tuple(GenericPhase)
