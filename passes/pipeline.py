"""Inspectable pass pipelines, independent of the target and pipeline state.

Stages bind an IR input and configuration to a pass, then delegate execution
to passes.run. Custom adapters handle transforms and other bookkeeping through
the same runners. number_stages() assigns stable occurrence selectors before
selection, so slicing or reordering a pipeline preserves capture resume points.
The caller owns verification. Stages identify full verification boundaries
and the phases of generic MIR they establish.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field, replace

from isel.phases import GenericPhase
from passes.run import PassRunContext, pass_name, run_pass


@dataclass(slots=True, frozen=True)
class Stage[TState]:
    function: Callable[..., object]
    input: Callable[[TState], object] = field(compare=False, repr=False)
    arguments: Callable[[TState], tuple[object, ...]] | None = field(
        default=None, compare=False, repr=False
    )
    keywords: Callable[[TState], dict[str, object]] | None = field(
        default=None, compare=False, repr=False
    )
    execute: Callable[[PassRunContext, TState], None] | None = field(
        default=None, compare=False, repr=False
    )
    full_before: bool = False
    full_after: bool = False
    occurrence: int = 1
    # The phase of generic MIR the stage establishes (isel/phases.py).
    phase: GenericPhase | None = None

    @property
    def name(self) -> str:
        return pass_name(self.function)

    @property
    def specifier(self) -> str:
        return self.name if self.occurrence == 1 else f"{self.name}@{self.occurrence}"

    def run(self, ctx: PassRunContext, state: TState) -> None:
        if self.execute is not None:
            self.execute(ctx, state)
            return
        args = self.arguments(state) if self.arguments is not None else ()
        kwargs = self.keywords(state) if self.keywords is not None else {}
        run_pass(ctx, self.function, self.input(state), *args, **kwargs)


def number_stages[TState](
    stages: tuple[Stage[TState], ...],
) -> tuple[Stage[TState], ...]:
    """Assign one-based occurrences in the complete pipeline, before selection."""
    counts: dict[str, int] = {}
    result = []
    for stage in stages:
        occurrence = counts.get(stage.name, 0) + 1
        counts[stage.name] = occurrence
        result.append(replace(stage, occurrence=occurrence))
    return tuple(result)


def stage_specifiers[TState](stages: tuple[Stage[TState], ...]) -> tuple[str, ...]:
    """Return selectors that retain their occurrences in the complete pipeline."""
    return tuple(stage.specifier for stage in stages)


def phase_stages[TState](
    stages: tuple[Stage[TState], ...],
) -> dict[GenericPhase, str]:
    """The short name of the stage that establishes each phase."""
    result: dict[GenericPhase, str] = {}
    for stage in stages:
        if stage.phase is not None:
            if stage.phase in result:
                raise ValueError(f"two stages establish {stage.phase.name}")
            result[stage.phase] = stage.name.rsplit(".", 1)[-1]
    return result
