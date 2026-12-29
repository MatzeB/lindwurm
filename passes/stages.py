"""The state a pipeline's stages share, and the stages every target has.

`StageContext` carries one function through a target's pipeline: the IR in
hand, the module, the driver's options and the function's policy. Options and
policy are the target's own types, which the stages here pass along without
reading. The stages that change what the state holds are built here: taking
the debug records and pseudo probes off the LLVM function, the transfer to
generic MIR, instruction selection and emission; the target supplies what
differs, such as its transfer options and selector. See doc/passes.md.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from functools import partial
from typing import TYPE_CHECKING, Any

from isel.debug_records import detach_debug_records
from isel.llvm2mir import llvm2mir
from isel.phases import GenericPhase
from isel.pseudo_probes import detach_pseudo_probes
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.transform import strip_definition
from mir.mifunction import MIFunction
from passes.pipeline import Stage, StageRole
from passes.run import PassRunContext, run_named_pass, run_pass_transform

if TYPE_CHECKING:
    from isel.metadata import MetadataValueIndex
    from llvm_ir.basic_block import BasicBlock
    from llvm_ir.data_layout import DataLayout
    from mir.mifunction import FunctionDebug
    from mir.mimodule import MIModule
    from mir.pseudo_probe import PseudoProbe


@dataclass(slots=True)
class StageContext[TOptions, TPolicy]:
    """Shared configuration and the current IR at a pipeline boundary."""

    options: TOptions
    pass_context: PassRunContext
    emit: Callable[[StageContext[TOptions, TPolicy]], None] = field(repr=False)
    # The LLVM function the stages before llvm2mir work on; None for MIR
    # input, and nothing after llvm2mir reads it.
    source: LLVMFunction | None
    module: MIModule
    policy: TPolicy
    value: LLVMFunction | MIFunction
    # The function's position among the module's definitions, which local
    # labels take, and whether its assembly ends the file.
    function_number: int = 0
    footer: bool = True
    # Whether the emission stage wrote the function's assembly.
    emitted: bool = False
    # What the debug records said, which the first stage takes off the
    # LLVM function and the transfer puts on the MIR function.
    debug: FunctionDebug | None = None
    detached_debug: bool = False
    # The blocks' pseudo probes, which the first stage takes off the IR.
    probes: Mapping[BasicBlock, tuple[PseudoProbe, ...]] | None = None
    metadata_index: MetadataValueIndex | None = field(default=None, repr=False)

    def llvm(self) -> LLVMFunction:
        assert self.source is not None, "MIR input has no LLVM function"
        return self.source

    @property
    def layout(self) -> DataLayout:
        return self.module.data_layout

    def mir(self) -> MIFunction:
        assert isinstance(self.value, MIFunction)
        return self.value


type AnyStageContext = StageContext[object, object]


def detach_stage[O, P]() -> Stage[StageContext[O, P]]:
    """Takes the debug records and pseudo probes off the LLVM function."""
    return Stage(detach_debug_records, StageContext.llvm, execute=_detach_debug)


def _detach_debug[O, P](ctx: PassRunContext, state: StageContext[O, P]) -> None:
    run_named_pass(
        ctx, detach_debug_records, state.llvm(), partial(_store_debug, state)
    )


def _store_debug[O, P](state: StageContext[O, P]) -> None:
    # Before the debug records: a probe's location alone does not put a
    # function into the debug information.
    state.probes = detach_pseudo_probes(state.llvm())
    state.debug = detach_debug_records(state.llvm())
    state.detached_debug = True


@dataclass(slots=True, frozen=True)
class _Transfer[O, P]:
    # The target's options of llvm2mir.
    keywords: Callable[[StageContext[O, P]], dict[str, object]]
    # The policy of the transferred function, from that of the LLVM one.
    adjust_policy: Callable[[MIFunction, P], P]
    # The stages that establish the phases, for messages.
    phase_stages: Callable[[], Mapping[GenericPhase, str]]
    # Whether the LLVM function's body goes once it is transferred.
    strip: Callable[[StageContext[O, P]], bool]

    def __call__(self, ctx: PassRunContext, state: StageContext[O, P]) -> None:
        keywords: dict[str, Any] = {
            "module": state.module,
            "probes": state.probes,
            **self.keywords(state),
        }
        state.value = run_pass_transform(ctx, llvm2mir, state.llvm(), **keywords)
        function = state.mir()
        state.policy = self.adjust_policy(function, state.policy)
        function.policy = state.policy
        function.phase_stages = self.phase_stages()
        if state.detached_debug:
            function.debug = state.debug
        if self.strip(state):
            # What follows reads MIR: whatever still reaches the LLVM
            # function finds a declaration (doc/mir_self_contained.md).
            strip_definition(state.llvm())


def transfer_stage[O, P](
    keywords: Callable[[StageContext[O, P]], dict[str, object]],
    adjust_policy: Callable[[MIFunction, P], P],
    phase_stages: Callable[[], Mapping[GenericPhase, str]],
    strip: Callable[[StageContext[O, P]], bool],
) -> Stage[StageContext[O, P]]:
    """The transfer of the LLVM function to generic MIR."""
    return Stage(
        llvm2mir,
        StageContext.llvm,
        execute=_Transfer(keywords, adjust_policy, phase_stages, strip),
        full_after=True,
        phase=GenericPhase.TRANSFERRED,
    )


@dataclass(slots=True, frozen=True)
class _Select[O, P]:
    select: Callable[[MIFunction, P], MIFunction]
    # The policy of the selected function.
    policy: Callable[[MIFunction], P]

    def __call__(self, ctx: PassRunContext, state: StageContext[O, P]) -> None:
        state.value = run_pass_transform(ctx, self.select, state.mir(), state.policy)
        state.policy = self.policy(state.mir())


def select_stage[O, P](
    select: Callable[[MIFunction, P], MIFunction],
    policy: Callable[[MIFunction], P],
) -> Stage[StageContext[O, P]]:
    """Instruction selection, which replaces the generic MIR function."""
    return Stage(
        select,
        StageContext.mir,
        execute=_Select(select, policy),
        full_after=True,
        role=StageRole.SELECT,
    )


@dataclass(slots=True, frozen=True)
class _Emit[O, P]:
    function: Callable[..., object]

    def __call__(self, ctx: PassRunContext, state: StageContext[O, P]) -> None:
        run_named_pass(ctx, self.function, state.mir(), partial(state.emit, state))


def emit_stage[O, P](
    function: Callable[..., object], *, full_before: bool = False
) -> Stage[StageContext[O, P]]:
    """Emission, under the name of `function`, through the driver's `emit`."""
    return Stage(
        function,
        StageContext.mir,
        execute=_Emit(function),
        full_before=full_before,
        role=StageRole.EMIT,
    )
