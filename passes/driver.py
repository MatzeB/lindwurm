"""The compile flow of the pass driver, the same for every target.

`cg_function()` compiles one LLVM function and `cg_mir()` runs stages on one
parsed MIR function. Both run the stages of the target's pipeline that
`selected_stages()` picks, verify the results, read MIR back where asked
(`--reparse-after`), and write the MIR where the pipeline stops, or let the
target's emission write assembly. `CGContext` holds what all functions of a
run share.

What is the target's reaches the flow as one `TargetDriver` record, which
the backend makes (`x86/driver.py`) and the context holds: its pipeline,
policies, verifier configuration, observers and emission. Stages that the
flow must find carry a `StageRole`. The flow imports no target.
See doc/passes.md.
"""

from __future__ import annotations

import argparse
import os
import sys
from collections.abc import Callable, Collection, Iterable, Mapping
from dataclasses import dataclass, field
from functools import partial
from io import StringIO
from typing import TYPE_CHECKING, TextIO

from ir.verify import context_str, print_verify_errors
from isel.llvm2mir import llvm2mir
from isel.metadata import MetadataValueIndex
from llvm_ir.target import ObjectFormat
from llvm_print.print import DataPrinter
from llvm_print.print import setup_dunder_str as llvm_setup_dunder_str
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from mir.module_data import data_block, llvm_references
from mir.notes import NotesPrinter
from mir.verify import check_function, check_generic_phase
from mir_print.print import dialect_imports, print_addrsig, print_target
from mir_print.print import print_file as print_mir_file
from mir_print.print import print_function as print_mir_function
from mir_print.print import setup_dunder_str as mir_setup_dunder_str
from passes.pipeline import Stage, StageRole, phase_stages, role_index, stage_specifiers
from passes.run import PassPipelineStopped, PassRunContext, boundary_selected
from passes.stages import AnyStageContext, StageContext

if TYPE_CHECKING:
    from asm_emit.elf_sections import ELFSections, SectionOptions
    from asm_emit.stack_metadata import StackSizeSections
    from debuginfo.module import ModuleDebug
    from debuginfo.target import DebugTarget
    from ir.print import PrintContext
    from llvm_ir.function import Function as LLVMFunction
    from llvm_ir.globals import GlobalValue
    from llvm_ir.module import Module
    from mir.mitarget import MITarget
    from mir.notes import Analysis
    from mir.verify import MIVerifyContext
    from passes.analysis import AnalysisManager

type Stages = tuple[Stage[AnyStageContext], ...]


@dataclass(slots=True, frozen=True)
class TargetDriver:
    """What the flow needs of a target. Every field is the target's to fill:
    a target without observers or analyses says so with empty ones."""

    name: str
    # The target's options of a run, from the driver's command line and
    # the section options read from it.
    options: Callable[[argparse.Namespace, SectionOptions], object]
    # The assembly names of a module's globals in an object format.
    symbol_names: Callable[[Iterable[GlobalValue], ObjectFormat], dict[str, str]]
    # What debug information needs of the target, given the assembly name
    # of a symbol; None while the target cannot write it, which refuses
    # input with a compile unit to emit.
    # A factory may also leave an object format without debug sections.
    debug_target: (
        Callable[[Callable[[str], str], ObjectFormat], DebugTarget | None] | None
    )
    # The numbered stages of the whole pipeline.
    pipeline: Callable[[], Stages]
    print_context: Callable[[TextIO], PrintContext]
    # Reads MIR text back, for --reparse-after.
    parse_mir: Callable[[TextIO], MIModule]
    # The target of the MIR module of an LLVM module, whose headers it
    # completes with the target's defaults.
    module_target: Callable[[Module], MITarget]
    # The policy of an LLVM function, refusing what the target cannot
    # compile, and that of a MIR function.
    llvm_policy: Callable[[CGContext, LLVMFunction], object]
    mir_policy: Callable[[CGContext, MIFunction], object]
    # Whether a policy is that of a naked function, which only the transfer
    # and emission see.
    naked: Callable[[object], bool]
    # Plans the ABI of a generic MIR function read between the stages of
    # StageRole.PLAN_ABI and StageRole.SELECT.
    plan_abi: Callable[[MIFunction], None]
    # The verifier's configuration for `function`: (function, full,
    # final_register_classes).
    verify_context: Callable[[MIFunction, bool, bool], MIVerifyContext]
    # Adds the target's observers to the context's pass hooks.
    observe: Callable[[CGContext], None]
    # Writes the function's assembly at the stage of StageRole.EMIT.
    emit_function: Callable[[CGContext, AnyStageContext], None]
    # Writes what follows the functions: (context, module, the names of the
    # functions defined, the globals or None for all of them).
    emit_module: Callable[
        [CGContext, Module, Collection[str], list[GlobalValue] | None], None
    ]
    # The options a capture's RUN header repeats for the target.
    capture_arguments: Callable[[CGContext], list[str]]
    # Short names of passes on the command line.
    pass_aliases: Mapping[str, str]
    # The analyses --print-analysis runs, by name.
    analyses: Mapping[str, Analysis]


def verify_each_default() -> bool:
    """Whether LLPARSE_VERIFY_EACH asks to verify every pass result."""
    return os.environ.get("LLPARSE_VERIFY_EACH", "") not in ("", "0")


@dataclass(slots=True)
class CGContext:
    """Codegen configuration with pass hooks registered once for all functions."""

    asm_out: TextIO
    symbol_names: dict[str, str]
    object_format: ObjectFormat = ObjectFormat.ELF
    elf_sections: ELFSections | None = None
    addrsig: tuple[str, ...] | None = None
    capture_codegen_flags: tuple[str, ...] = ()
    stack_sizes: StackSizeSections | None = None
    stack_usage: list[bytes] | None = None
    input_name: str = ""
    use_ctors: bool = False
    pass_context: PassRunContext = field(default_factory=PassRunContext, repr=False)
    capture: bool = False
    capture_header: str | None = field(default=None, init=False)
    output_target: MITarget | None = field(default=None, init=False)
    # What the data blocks written so far held, and the LLVM definitions the
    # first block is written for.
    data_printer: DataPrinter | None = field(default=None, init=False, repr=False)
    data_definitions: list[LLVMFunction] = field(
        default_factory=list, init=False, repr=False
    )
    # The MIR module of the LLVM module being compiled, made on first use.
    mir_module: MIModule | None = field(default=None, init=False, repr=False)
    mir_module_source: Module | None = field(default=None, init=False, repr=False)
    metadata_index: MetadataValueIndex = field(
        default_factory=MetadataValueIndex, init=False, repr=False
    )
    output_dialects: set[str] = field(default_factory=set, init=False)
    run_passes: tuple[str, ...] | None = None
    # Stage specifiers after which the function is printed and read back,
    # or ("all",) for every stage that leaves MIR; with check_reparse, what
    # was read must print as the text it was read from.
    reparse_after: tuple[str, ...] | None = None
    check_reparse: bool = False
    # Whether every MIR pass result is verified; a test that verifies the
    # same compilation another way may save the time.
    verify: bool = True
    # Promote light CFG verification to a full check after every stage.
    verify_each: bool = field(default_factory=verify_each_default, kw_only=True)
    full_after: bool = field(default=False, init=False)
    final_classes: bool = field(default=False, init=False)
    # Stages since the last full check, in diagnostic order.
    unverified: list[str] = field(default_factory=list, init=False, repr=False)
    # Whether the first data block holds all of the module's globals rather
    # than those its functions refer to (--capture-data=all).
    capture_all_data: bool = False
    # Whether a capture's RUN header resumes the rest of the pipeline.
    capture_to_end: bool = False
    # Whether some function's assembly was written, and where the output of
    # each function and of the module starts in a StringIO asm_out.
    emitted: bool = field(default=False, init=False)
    output_marks: list[tuple[str | None, int]] = field(
        default_factory=list, init=False, repr=False
    )
    # Analyses whose notes go with the printed MIR (mir/notes.py).
    print_analyses: tuple[str, ...] = ()
    # The module's debug information, whose sections follow its globals.
    debug: ModuleDebug | None = field(default=None, repr=False)
    start_before: str | None = None
    start_after: str | None = None
    # The target, and its options for this run, which only it reads.
    target: TargetDriver = field(kw_only=True, repr=False)
    options: object = field(kw_only=True, repr=False)
    # The names of the stages after which register classes are final.
    classes_final: frozenset[str] = field(init=False, repr=False)

    def __post_init__(self) -> None:
        self.classes_final = frozenset(
            stage.name
            for stage in self.target.pipeline()
            if stage.role is StageRole.CLASSES_FINAL
        )
        if self.verify:
            self.pass_context.hooks_after.insert(0, partial(verify_mir, self))
        self.target.observe(self)


def check_mir(
    target: TargetDriver,
    function: MIFunction,
    where: str,
    *,
    final_register_classes: bool = False,
    full: bool = True,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Verify `function`, and exit with the errors if it fails."""
    verify_ctx = target.verify_context(function, full, final_register_classes)
    with context_str(verify_ctx, where):
        check_function(verify_ctx, function, full=full, am=am)
    if print_verify_errors(verify_ctx, "Function check failed:"):
        sys.exit(1)


def check_selection_input(ctx: CGContext, state: AnyStageContext) -> None:
    """Check just the accumulated type guarantees before generic MIR goes away."""
    function = state.mir()
    verify_ctx = ctx.target.verify_context(function, True, False)
    check_generic_phase(verify_ctx, function)
    if print_verify_errors(verify_ctx, "Generic phase check failed before selection:"):
        sys.exit(1)


def verify_mir(
    ctx: CGContext, run_ctx: PassRunContext, name: str, value: object
) -> None:
    """Check the graph at every stage and audit analyses at full points."""
    if not isinstance(value, MIFunction):
        return
    ctx.unverified.append(name)
    if name in ctx.classes_final:
        ctx.final_classes = True
    if (
        ctx.full_after
        or ctx.verify_each
        or boundary_selected(run_ctx, run_ctx.pass_index, name, after=True)
    ):
        verify_deferred(ctx, value)
    else:
        check_mir(ctx.target, value, f"after {name}", full=False)


def verify_deferred(ctx: CGContext, value: object) -> None:
    """Promote the latest boundary once, naming all stages since the last full check."""
    if not ctx.unverified:
        return
    where = f"after {', '.join(ctx.unverified)}"
    ctx.unverified.clear()
    if isinstance(value, MIFunction):
        check_mir(
            ctx.target,
            value,
            where,
            final_register_classes=ctx.final_classes,
            am=ctx.pass_context.analyses(value),
        )


def cg_function(
    ctx: CGContext,
    llvm_function: LLVMFunction,
    function_number: int,
    *,
    footer: bool = True,
) -> None:
    """Run the verified generic-to-machine pipeline for one function.

    Include the assembly footer unless the caller will emit it for the module.
    """
    llvm_setup_dunder_str()
    mir_setup_dunder_str(ctx.target.print_context)
    target = ctx.target.module_target(llvm_function.parent)
    policy = ctx.target.llvm_policy(ctx, llvm_function)
    module = _mir_module(ctx, llvm_function.parent, target)
    state = StageContext(
        ctx.options,
        ctx.pass_context,
        partial(ctx.target.emit_function, ctx),
        llvm_function,
        module,
        policy,
        llvm_function,
        function_number=function_number,
        footer=footer,
        metadata_index=ctx.metadata_index,
    )
    try:
        _run_function(ctx, state)
    finally:
        # The module holds only the functions in flight.
        if isinstance(state.value, MIFunction) and state.value.module is module:
            module.remove(state.value)


def _mir_module(ctx: CGContext, llvm_module: Module, target: MITarget) -> MIModule:
    """The MIR module for the functions of `llvm_module`."""
    if ctx.mir_module is None or ctx.mir_module_source is not llvm_module:
        ctx.mir_module = MIModule(target, data=llvm_module, addrsig=ctx.addrsig)
        ctx.mir_module_source = llvm_module
    return ctx.mir_module


def _maybe_reparse(
    ctx: CGContext, state: AnyStageContext, stage: Stage[AnyStageContext]
) -> None:
    """Continue with the function as its MIR text reads back, if the driver
    was asked to after `stage` (`--reparse-after`): the check that MIR holds
    what the remaining passes need (doc/mir_self_contained.md)."""
    target = ctx.target
    pipeline = target.pipeline()
    index = pipeline.index(stage)
    selectors = ctx.reparse_after
    assert selectors is not None
    if "all" not in selectors and stage_specifiers(pipeline)[index] not in selectors:
        return
    verify_deferred(ctx, state.value)
    text = StringIO()
    # A MIR input can still hold other functions waiting for their turn.
    print_mir_file(target.print_context(text), state.module, only=state.mir())
    parsed = target.parse_mir(StringIO(text.getvalue()))
    (function,) = parsed.functions
    if ctx.check_reparse:
        # What was read prints as the text it was read from; the next pass
        # verifies its result.
        reprinted = StringIO()
        print_mir_file(target.print_context(reprinted), parsed)
        if reprinted.getvalue() != text.getvalue():
            raise AssertionError(f"MIR after {stage.name} reprints differently")
    # The next stage needs the ABI plan if it runs after the plan was made
    # and before selection, which ends generic MIR and the plan's use.
    if (
        role_index(pipeline, StageRole.PLAN_ABI)
        <= index
        < role_index(pipeline, StageRole.SELECT)
    ):
        target.plan_abi(function)
    old = state.mir()
    function.generic_phase = old.generic_phase
    function.phase_stages = old.phase_stages
    assert old.module is not None
    ctx.pass_context.forget(old)
    old.module.remove(old)
    # The function goes on in the module it was read into, with the data
    # that module read.
    assert function.module is not None
    state.module = function.module
    state.policy = target.mir_policy(ctx, function)
    function.policy = state.policy
    state.value = function
    if ctx.verify:
        check_mir(
            target,
            function,
            "after reparsing",
            final_register_classes=ctx.final_classes,
            am=ctx.pass_context.analyses(function),
        )


def _run_stages(ctx: CGContext, state: AnyStageContext, stages: Stages) -> bool:
    try:
        return _execute_stages(ctx, state, stages)
    finally:
        ctx.pass_context.clear_analyses()
        ctx.final_classes = ctx.full_after = False
        ctx.unverified.clear()


def _execute_stages(ctx: CGContext, state: AnyStageContext, stages: Stages) -> bool:
    """Check observed boundaries before printing, including stop-before."""
    if ctx.target.naked(state.policy):
        stages = tuple(
            stage
            for stage in stages
            if stage.function is llvm2mir or stage.role is StageRole.EMIT
        )
    last_index = 0
    try:
        for current_index, stage in enumerate(stages):
            last_index = current_index
            run = state.pass_context
            if stage.full_before or boundary_selected(
                run, run.pass_index, stage.name, after=False
            ):
                verify_deferred(ctx, state.value)
            elif stage.role is StageRole.SELECT and ctx.unverified:
                # A full check (including --verify-each) clears unverified
                # and has already checked the phase.
                check_selection_input(ctx, state)
            # Check the last unscheduled result before any scheduler
            # consumer, sharing the walk with the stage's after-check.
            last = current_index == len(stages) - 1
            ctx.full_after = stage.full_after or (
                stage.role is not StageRole.EMIT
                if last
                else stages[current_index + 1].full_before
            )
            stage.run(state.pass_context, state)
            if ctx.reparse_after is not None and isinstance(state.value, MIFunction):
                _maybe_reparse(ctx, state, stage)
    except PassPipelineStopped as stopped:
        verify_deferred(ctx, stopped.value)
        write_stopped(ctx, state, stopped.value, stages, last_index)
        return False
    return True


def _run_function(ctx: CGContext, state: AnyStageContext) -> None:
    if not _run_stages(ctx, state, selected_stages(ctx)):
        return
    if state.emitted:
        return
    if isinstance(state.value, MIFunction):
        write_mir(ctx, state, state.value)
    else:
        ctx.asm_out.write(str(state.value))


def mark_output(ctx: CGContext, name: str | None) -> None:
    """Note where the output of function `name`, or with None the module's,
    starts, for output blocks of assembly, which do not scan as MIR."""
    if isinstance(ctx.asm_out, StringIO):
        ctx.output_marks.append((name, ctx.asm_out.tell()))


def write_mir(ctx: CGContext, state: AnyStageContext, function: MIFunction) -> None:
    target = state.module.target
    out = ctx.target.print_context(ctx.asm_out)
    if ctx.output_target is None:
        print_target(out, target)
        print_addrsig(out, state.module.addrsig)
        ctx.output_target = target
    elif target != ctx.output_target:
        raise ValueError("MIR output functions must share a target")
    # The first data block holds what all functions to be written need, as
    # far as that is known up front: those of the module in hand and the
    # LLVM definitions still to come. A function that needs more gets it in
    # a block of its own before it.
    data = state.module.data
    if data is not None:
        if ctx.data_printer is None or ctx.data_printer.module is not data:
            ctx.data_printer = DataPrinter(data)
            extra = llvm_references(ctx.data_definitions)
            if ctx.capture_all_data:
                extra.extend(data.globals)
            elif (
                ctx.elf_sections is not None
                and (used := data.symbols.get("llvm.used")) is not None
            ):
                extra.append(used)
            out.write(data_block(state.module, printer=ctx.data_printer, extra=extra))
        out.write(data_block(state.module, [function], ctx.data_printer))
    # Functions are written as they are done, so a dialect is imported where
    # one first needs it.
    for dialect, alias in dialect_imports(out, function).items():
        if dialect not in ctx.output_dialects:
            out.write(f"{alias} = import {dialect}\n")
            ctx.output_dialects.add(dialect)
    if ctx.print_analyses:
        out.print_notes = NotesPrinter(
            [
                (name.rsplit(".", 1)[-1], ctx.target.analyses[name](function))
                for name in ctx.print_analyses
            ]
        )
    print_mir_function(out, function)


def write_stopped(
    ctx: CGContext,
    state: AnyStageContext,
    value: object,
    stages: Stages,
    index: int,
) -> None:
    if ctx.capture:
        if not isinstance(value, MIFunction):
            raise ValueError("--capture requires a MIR stop boundary")
        run = ctx.pass_context
        before = (
            run.stop_before == stages[index].name
            or run.stop_before_index == run.pass_index - 1
        )
        following = index if before else index + 1
        selector = ""
        if following < len(stages):
            selector = stages[following].specifier
        header = (
            f"// RUN: --start-before={selector}\n"
            if ctx.capture_to_end and selector
            else f"// RUN: --run-pass={selector}\n"
        )
        flags = [*ctx.target.capture_arguments(ctx), *ctx.capture_codegen_flags]
        if flags:
            header = header.rstrip("\n") + " " + " ".join(flags) + "\n"
        if ctx.capture_header is None:
            ctx.asm_out.write(header)
            ctx.capture_header = header
        elif ctx.capture_header != header:
            raise ValueError("captured functions require the same RUN options")
    if isinstance(value, MIFunction):
        write_mir(ctx, state, value)
    else:
        ctx.asm_out.write(str(value))


def selected_stages(ctx: CGContext, *, mir: bool = False) -> Stages:
    stages = ctx.target.pipeline()
    selectors = stage_specifiers(stages)
    if ctx.run_passes is not None:
        return tuple(stages[selectors.index(name)] for name in ctx.run_passes)
    start = ctx.start_before or ctx.start_after
    if start is not None:
        return stages[selectors.index(start) + (ctx.start_after is not None) :]
    # A header or explicit CLI option selects passes; MIR has no resume state.
    return () if mir else stages


def emits(stages: Stages) -> bool:
    """Whether `stages` end in the target's emission."""
    return any(stage.role is StageRole.EMIT for stage in stages)


def cg_mir(ctx: CGContext, function: MIFunction, function_number: int = 0) -> None:
    """Run requested stages on parsed MIR and print the verified result, or
    the assembly if the stages end in emission. `function_number` is the
    function's position in its file, which local labels take."""
    target = ctx.target
    llvm_setup_dunder_str()
    mir_setup_dunder_str(target.print_context)
    stages = selected_stages(ctx, mir=True)
    pipeline = target.pipeline()
    first_stage_index = pipeline.index(stages[0]) if stages else -1
    function.phase_stages = phase_stages(pipeline)
    if stages and (ctx.start_before or ctx.start_after):
        # A capture resumes with the last completed milestone. Selection
        # replaces generic MIR and ends the guarantees on it.
        for stage in reversed(pipeline[:first_stage_index]):
            if stage.role is StageRole.SELECT:
                break
            if stage.phase is not None:
                function.generic_phase = stage.phase
                break
    check_mir(target, function, "after parsing")
    # The first stage needs the ABI plan if it comes after the plan was
    # made, up to selection (_maybe_reparse).
    if (
        role_index(pipeline, StageRole.PLAN_ABI)
        < first_stage_index
        <= role_index(pipeline, StageRole.SELECT)
    ):
        target.plan_abi(function)
    assert function.module is not None
    state = StageContext(
        ctx.options,
        ctx.pass_context,
        partial(target.emit_function, ctx),
        None,
        function.module,
        target.mir_policy(ctx, function),
        function,
        function_number=function_number,
        footer=False,
    )
    function.policy = state.policy
    if not _run_stages(ctx, state, stages):
        return
    if not state.emitted:
        write_mir(ctx, state, state.mir())
