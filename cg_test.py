#!/usr/bin/env python3
"""Compile through generic MIR, legalization, x86 selection and machine passes.

Every phase is independently printable, and every MIR result is verified.
Stop options can inspect LLVM preparation, generic MIR, and selected MIR.
"""

from __future__ import annotations

# Before any other module of ours: LLPARSE_HASH_SEED (doc/determinism.md).
import llvm_ir.identity  # noqa: F401

# isort: split

import argparse
import importlib
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
from collections.abc import Callable, Collection, Iterator, Mapping
from contextlib import contextmanager
from dataclasses import dataclass, field, replace
from functools import partial
from io import StringIO, TextIOWrapper
from pathlib import Path
from sys import stderr
from typing import BinaryIO, TextIO

import x86.isel as x86_isel
from analysis.block_frequency import BlockFrequencyInfo
from analysis.function_cost import (
    FunctionCost,
    estimate_function_cost,
    print_cost_comparison,
)
from analysis.register_pressure import RegisterPressure, print_register_pressure
from asm_emit.addrsig import address_significant_symbols, emit_addrsig
from asm_emit.elf_sections import (
    ELFSections,
    SectionOptions,
    add_section_arguments,
    retained_names,
)
from asm_emit.format import (
    function_alignment,
    function_comdat_group,
    global_symbol_names,
)
from asm_emit.stack_metadata import (
    StackSizeSections,
    stack_usage_entry,
    warn_stack_size,
)
from debuginfo.module import ModuleDebug, UnsupportedDebugInfoError
from debuginfo.verify import dump_object
from ir.ir import Block
from ir.verify import context_str, print_verify_errors
from isel.llvm2mir import llvm2mir
from isel.memory_disambiguate import DISAMBIGUATION_CHOICES
from isel.metadata import MetadataValueIndex
from isel.rewrite_debug import (
    RewriteDebug,
    print_rewrite_limits,
    print_rewrite_statistics,
    rewrite_debugging,
)
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.globals import GlobalValue
from llvm_ir.globals import GlobalVariable as LLVMGlobalVariable
from llvm_ir.keywords import InvalidKeywordError
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat, recommended_object_format
from llvm_ir.transform import strip_debug_info
from llvm_parse.parser import parse
from llvm_print.print import DataPrinter
from llvm_print.print import setup_dunder_str as llvm_setup_dunder_str
from mir import analyses
from mir.cfg_analyses import dominator_notes, frequency_notes, postdominator_notes
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from mir.mitarget import MITarget
from mir.module_data import data_block, llvm_references, mir_symbol_uses
from mir.notes import Analysis, NotesPrinter
from mir.output_blocks import (
    OutputBlockError,
    check_text,
    read_test_file,
    split_marked_output,
    split_output,
    update_text,
)
from mir.verify import MIVerifyContext, check_function, check_generic_phase
from mir_parse.parse import ParseError
from mir_print.print import dialect_imports, print_addrsig, print_target
from mir_print.print import print_file as print_mir_file
from mir_print.print import print_function as print_mir_function
from mir_print.print import setup_dunder_str as mir_setup_dunder_str
from passes.analysis import AnalysisManager
from passes.pipeline import Stage, stage_specifiers
from passes.run import (
    PassPipelineStopped,
    PassRunContext,
    boundary_selected,
    pass_name,
)
from regalloc.analyses import liveness_notes, loops_notes, state_notes
from regalloc.check import (
    ValueFlowSnapshot,
    check_value_flow,
    snapshot_value_flow,
)
from regalloc.context import REGALLOC_EXPERIMENTS
from scheduler.block_layout import LayoutTies, layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from scheduler.pressure import PressureScheduleStatistics, print_schedule_statistics
from x86.available_registers import missing_register_units
from x86.codegen_options import (
    add_codegen_arguments,
    capture_codegen_argument,
    codegen_argument_error,
    codegen_arguments,
)
from x86.combine import x86_combine
from x86.cost import X86CostModel, estimate_layout_cost
from x86.debug_info import X86DebugTarget
from x86.dialect import X86_DIALECT
from x86.emit import (
    x86_assembly_format,
    x86_emit_exception_data,
    x86_emit_function,
    x86_emit_module_preamble,
)
from x86.emit_data import x86_emit_globals
from x86.evex import x86_use_evex_forms
from x86.frame import x86_layout_frame
from x86.gen.features import X86Feature
from x86.inline_asm import InlineAsmRefusedError
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import plan_x86_abi
from x86.isel.legalize import X86_SCALAR_LEGALIZATION, prune_constant_pool
from x86.isel.vector_legalize import widest_vector_policy
from x86.lsda import ModuleExceptions, exception_table_notes
from x86.naked import check_naked_body
from x86.parse import parse_mir
from x86.passes import (
    PHASE_STAGES,
    PLACE_FOLDS,
    StageContext,
    X86PipelineOptions,
    configured_policy,
    pipeline_stages,
    x86_place_operations,
    x86_schedule,
    x86_split_critical_edges,
)
from x86.policy import function_policy, x86_policy
from x86.print import print_context
from x86.regalloc import (
    UNSPILLABLE_REGISTERS,
    VALUE_FLOW_HOOKS,
    x86_allocate_registers,
)
from x86.regalloc_analyses import x86_flow_notes, x86_pressure_notes
from x86.register_pressure import x86_register_pressure
from x86.target_info import effective_target, resolve_module_target, resolve_target
from x86.unwind import cfi_notes


def verify_each_default() -> bool:
    """Whether LLPARSE_VERIFY_EACH asks to verify every pass result."""
    return os.environ.get("LLPARSE_VERIFY_EACH", "") not in ("", "0")


@dataclass(slots=True)
class CGContext(X86PipelineOptions):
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
    intel_asm: bool = False
    pass_context: PassRunContext = field(default_factory=PassRunContext, repr=False)
    regalloc_cost_out: TextIO | None = None
    emit_cost_out: TextIO | None = None
    fp80_stack_regions: bool = True
    register_pressure_out: TextIO | None = None
    register_pressures: dict[str, RegisterPressure] | None = None
    # Check that allocation preserved value flow (regalloc/check.py).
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
    # What the module's exception tables refer to, written at its end.
    module_exceptions: ModuleExceptions | None = None
    # The module's debug information, whose sections follow its globals.
    debug: ModuleDebug | None = field(default=None, repr=False)
    start_before: str | None = None
    start_after: str | None = None
    value_flow: ValueFlowSnapshot | None = field(default=None, repr=False)

    def __post_init__(self) -> None:
        ctx = self.pass_context
        if self.verify:
            ctx.hooks_after.insert(0, partial(verify_mir, self))
        if self.check_regalloc:
            ctx.hooks_before.append(partial(before_value_flow, self))
            ctx.hooks_after.insert(1, partial(after_value_flow, self))
        if self.regalloc_cost_out is not None:
            ctx.measurements[x86_allocate_registers] = partial(
                measure_allocation, self.regalloc_cost_out, X86CostModel()
            )
        if self.emit_cost_out is not None:
            ctx.hooks_after.append(partial(after_block_layout, self))
        if (
            self.register_pressure_out is not None
            or self.register_pressures is not None
        ):
            ctx.hooks_after.append(partial(after_schedule_pressure, self))


def after_schedule_pressure(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(x86_schedule):
        return
    assert isinstance(value, MIFunction)
    pressure = x86_register_pressure(value)
    if ctx.register_pressures is not None:
        ctx.register_pressures[value.name] = pressure
    if ctx.register_pressure_out is not None:
        print_register_pressure(value.name, pressure, ctx.register_pressure_out)
        if ctx.schedule_statistics is not None:
            print_schedule_statistics(
                value.name, ctx.schedule_statistics, ctx.register_pressure_out
            )
            # The pass adds to it; the next function starts from zero.
            ctx.schedule_statistics = PressureScheduleStatistics()


def check_mir(
    function: MIFunction,
    where: str,
    *,
    final_register_classes: bool = False,
    full: bool = True,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Verify `function`, and exit with the errors if it fails."""
    verify_ctx = MIVerifyContext(
        scalar_policy=X86_SCALAR_LEGALIZATION,
        unspillable=UNSPILLABLE_REGISTERS,
        final_register_classes=final_register_classes,
        dialect=X86_DIALECT,
    )
    if function.policy is not None:
        if full and function.generic_phase is not None:
            verify_ctx.vector_policy = widest_vector_policy(function_policy(function))
        features = function_policy(function).features
        verify_ctx.unavailable = missing_register_units(features)
    with context_str(verify_ctx, where):
        check_function(verify_ctx, function, full=full, am=am)
    if print_verify_errors(verify_ctx, "Function check failed:"):
        sys.exit(1)


def check_selection_input(state: StageContext) -> None:
    """Check just the accumulated type guarantees before generic MIR goes away."""
    ctx = MIVerifyContext(
        scalar_policy=X86_SCALAR_LEGALIZATION,
        vector_policy=widest_vector_policy(state.policy),
        dialect=X86_DIALECT,
    )
    check_generic_phase(ctx, state.mir())
    if print_verify_errors(ctx, "Generic phase check failed before selection:"):
        sys.exit(1)


def verify_mir(
    ctx: CGContext, run_ctx: PassRunContext, name: str, value: object
) -> None:
    """Check the graph at every stage and audit analyses at full points."""
    if not isinstance(value, MIFunction):
        return
    ctx.unverified.append(name)
    if name == pass_name(x86_use_evex_forms):
        ctx.final_classes = True
    if (
        ctx.full_after
        or ctx.verify_each
        or boundary_selected(run_ctx, run_ctx.pass_index, name, after=True)
    ):
        verify_deferred(ctx, value)
    else:
        check_mir(value, f"after {name}", full=False)


def verify_deferred(ctx: CGContext, value: object) -> None:
    """Promote the latest boundary once, naming all stages since the last full check."""
    if not ctx.unverified:
        return
    where = f"after {', '.join(ctx.unverified)}"
    ctx.unverified.clear()
    if isinstance(value, MIFunction):
        check_mir(
            value,
            where,
            final_register_classes=ctx.final_classes,
            am=ctx.pass_context.analyses(value),
        )


# The passes whose results preserve the value flow from before allocation.
_VALUE_FLOW_PASSES = (pass_name(x86_allocate_registers), pass_name(hoist_edge_moves))


def before_value_flow(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(x86_allocate_registers):
        return
    assert isinstance(value, MIFunction)
    ctx.value_flow = snapshot_value_flow(value, VALUE_FLOW_HOOKS)


def after_value_flow(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    """Check value flow after each pass that keeps it, once verified."""
    if name not in _VALUE_FLOW_PASSES:
        return
    assert isinstance(value, MIFunction)
    snapshot = ctx.value_flow
    assert snapshot is not None
    errors = check_value_flow(value, snapshot, VALUE_FLOW_HOOKS)
    if name == _VALUE_FLOW_PASSES[-1]:
        ctx.value_flow = None
    if errors:
        print(f"Value flow check failed after {name} in {value.name}:", file=stderr)
        for error in errors:
            print(f"  {error}", file=stderr)
        sys.exit(1)


def measure_allocation(
    out: TextIO, model: X86CostModel, run: PassRunContext, value: object
) -> Callable[[], None]:
    """Compare against input weights with the cost model's CFG consistency check."""
    assert isinstance(value, MIFunction)
    weights = run.analyses(value).get_analysis(analyses.frequencies)
    before = estimate_function_cost(value, weights, model)
    return partial(_report_allocation, out, model, value, weights, before)


def _report_allocation(
    out: TextIO,
    model: X86CostModel,
    function: MIFunction,
    weights: BlockFrequencyInfo[Block],
    before: FunctionCost,
) -> None:
    after = estimate_function_cost(function, weights, model)
    print_cost_comparison(function.name, before, after, out)


def after_block_layout(
    ctx: CGContext, run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(layout_blocks):
        return
    assert isinstance(value, MIFunction)
    out = ctx.emit_cost_out
    assert out is not None
    cost = estimate_layout_cost(
        value, am=run_ctx.analyses(value), fp80_stack_regions=ctx.fp80_stack_regions
    )
    out.write(f"Function cost after block layout for {value.name} (heuristic units):\n")
    out.write(f"  static: {cost.static:.3f}\n")
    out.write(f"  weighted per entry: {cost.weighted:.3f}\n")
    if cost.capped_blocks:
        out.write(f"  frequency cap applied to {cost.capped_blocks} blocks\n")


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
    mir_setup_dunder_str(print_context)
    resolve_module_target(llvm_function.parent)
    policy = configured_policy(
        ctx, replace(x86_policy(llvm_function), object_format=ctx.object_format)
    )
    if policy.naked:
        check_naked_body(llvm_function)
    module = _mir_module(ctx, llvm_function.parent)
    state = StageContext(
        ctx,
        ctx.pass_context,
        partial(_emit_function, ctx),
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


def _mir_module(ctx: CGContext, llvm_module: Module) -> MIModule:
    """The MIR module for the functions of `llvm_module`."""
    if ctx.mir_module is None or ctx.mir_module_source is not llvm_module:
        ctx.mir_module = MIModule(
            effective_target(
                llvm_module.target_triple, llvm_module.data_layout.specification_bytes
            ),
            data=llvm_module,
            addrsig=ctx.addrsig,
        )
        ctx.mir_module_source = llvm_module
    return ctx.mir_module


def _maybe_reparse(
    ctx: CGContext, state: StageContext, stage: Stage[StageContext]
) -> None:
    """Continue with the function as its MIR text reads back, if the driver
    was asked to after `stage` (`--reparse-after`): the check that MIR holds
    what the remaining passes need (doc/mir_self_contained.md)."""
    pipeline = pipeline_stages()
    index = pipeline.index(stage)
    selectors = ctx.reparse_after
    assert selectors is not None
    if "all" not in selectors and stage_specifiers(pipeline)[index] not in selectors:
        return
    verify_deferred(ctx, state.value)
    text = StringIO()
    print_mir_file(print_context(text), state.module)
    parsed = parse_mir(StringIO(text.getvalue()))
    (function,) = parsed.functions
    if ctx.check_reparse:
        # What was read prints as the text it was read from; the next pass
        # verifies its result.
        reprinted = StringIO()
        print_mir_file(print_context(reprinted), parsed)
        if reprinted.getvalue() != text.getvalue():
            raise AssertionError(f"MIR after {stage.name} reprints differently")
    abi_plan_index = next(
        i for i, stage in enumerate(pipeline) if stage.name == pass_name(plan_x86_abi)
    )
    if index >= abi_plan_index and any(
        operation.name.namespace == "generic"
        for block in function
        for operation in block
    ):
        plan_x86_abi(function)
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
    state.policy = configured_policy(
        ctx, replace(function_policy(function), object_format=ctx.object_format)
    )
    function.policy = state.policy
    state.value = function
    if ctx.verify:
        check_mir(
            function,
            "after reparsing",
            final_register_classes=ctx.final_classes,
            am=ctx.pass_context.analyses(function),
        )


def _run_stages(
    ctx: CGContext, state: StageContext, stages: tuple[Stage[StageContext], ...]
) -> bool:
    try:
        return _execute_stages(ctx, state, stages)
    finally:
        ctx.pass_context.clear_analyses()
        ctx.final_classes = ctx.full_after = False
        ctx.unverified.clear()


def _execute_stages(
    ctx: CGContext, state: StageContext, stages: tuple[Stage[StageContext], ...]
) -> bool:
    """Check observed boundaries before printing, including stop-before."""
    if state.policy.naked:
        stages = tuple(
            stage
            for stage in stages
            if stage.function is llvm2mir or stage.function is x86_emit_function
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
            elif stage.function is x86_select_instructions and ctx.unverified:
                # A full check (including --verify-each) clears unverified
                # and has already checked the phase.
                check_selection_input(state)
            # Check the last unscheduled result before any scheduler
            # consumer, sharing the walk with the stage's after-check.
            last = current_index == len(stages) - 1
            ctx.full_after = stage.full_after or (
                stage.function is not x86_emit_function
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


def _run_function(ctx: CGContext, state: StageContext) -> None:
    if not _run_stages(ctx, state, selected_stages(ctx)):
        return
    if state.emitted:
        return
    if isinstance(state.value, MIFunction):
        write_mir(ctx, state, state.value)
    else:
        ctx.asm_out.write(str(state.value))


def _emit_function(ctx: CGContext, state: StageContext) -> None:
    """Write the function's assembly, and its constant pool after it."""
    function = state.mir()
    policy = state.policy
    # The symbol and its attributes are those of its declaration in the data.
    declaration = function.declaration
    assert declaration is not None
    # MIR-owned pool entries are named and emitted with their function,
    # those the final code still reads: passes after selection remove loads
    # that became dead.
    prune_constant_pool(function)
    constant_pool = [
        constant
        for constant in function.constant_pool
        if isinstance(constant, LLVMGlobalVariable)
    ]
    ctx.symbol_names.update(
        global_symbol_names(constant_pool, x86_assembly_format(ctx.object_format))
    )
    out = StringIO()
    x86_emit_function(
        out,
        function.name,
        function,
        function_number=state.function_number,
        linkage=declaration.linkage,
        symbol_names=ctx.symbol_names,
        alignment=function_alignment(declaration, policy.function_alignment),
        object_format=ctx.object_format,
        visibility=declaration.visibility,
        avx=X86Feature.FeatureAVX in policy.features,
        naked=policy.naked,
        rtlib_use_got=policy.rtlib_use_got,
        unwind_table=policy.unwind_table,
        module_exceptions=ctx.module_exceptions,
        comdat=function_comdat_group(declaration),
        footer=state.footer,
        fp80_stack_regions=ctx.fp80_stack_regions,
        debug=ctx.debug,
        line_run_entry_jump=policy.line_run_entry_jump,
        sections=ctx.elf_sections,
        stack_sizes=ctx.stack_sizes,
    )
    if ctx.stack_usage is not None:
        ctx.stack_usage.append(stack_usage_entry(function, ctx.input_name))
    warn_stack_size(sys.stderr, function, policy.warn_stack_size)
    if constant_pool:
        x86_emit_globals(
            out,
            constant_pool,
            ctx.symbol_names,
            object_format=ctx.object_format,
            data_layout=state.layout,
            footer=False,
            sections=ctx.elf_sections,
            pool_function=declaration,
        )
    if not ctx.emitted:
        x86_emit_module_preamble(ctx.asm_out, state.module.data, intel=ctx.intel_asm)
    _mark_output(ctx, function.name)
    ctx.asm_out.write(out.getvalue())
    state.emitted = True
    ctx.emitted = True


# The lines that frame a function's assembly, which `--asm=body` leaves out:
# its section, symbol and alignment directives, not the indented ones that
# align blocks.
_FRAME_LINE = re.compile(r"\.(text|globl|p2align|type|size)\b|\.Lfunc_end\d+:$")


def asm_body(
    text: str, marks: list[tuple[str | None, int]]
) -> tuple[str, list[tuple[str | None, int]]]:
    """The view `--asm=body` gives of the output `text` and its `marks`
    (_mark_output): each function's part without the lines that frame it.
    What comes before the first mark and the module's part stay whole."""
    if not marks:
        return text, marks
    starts = [offset for _, offset in marks] + [len(text)]
    pieces = [text[: starts[0]]]
    length = starts[0]
    viewed: list[tuple[str | None, int]] = []
    for (name, start), end in zip(marks, starts[1:], strict=True):
        part = text[start:end]
        if name is not None:
            part = "".join(
                line for line in part.splitlines(True) if not _FRAME_LINE.match(line)
            )
        viewed.append((name, length))
        pieces.append(part)
        length += len(part)
    return "".join(pieces), viewed


def _mark_output(ctx: CGContext, name: str | None) -> None:
    """Note where the output of function `name`, or with None the module's,
    starts, for output blocks of assembly, which do not scan as MIR."""
    if isinstance(ctx.asm_out, StringIO):
        ctx.output_marks.append((name, ctx.asm_out.tell()))


def write_mir(ctx: CGContext, state: StageContext, function: MIFunction) -> None:
    target = state.module.target
    out = print_context(ctx.asm_out)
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
                (name.rsplit(".", 1)[-1], ANALYSES[name](function))
                for name in ctx.print_analyses
            ]
        )
    print_mir_function(out, function)


def write_stopped(
    ctx: CGContext,
    state: StageContext,
    value: object,
    stages: tuple[Stage[StageContext], ...],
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
        if ctx.static_relocation:
            header = header.rstrip("\n") + " --relocation-model=static\n"
        section_flags = [*ctx.section_options.arguments(), *ctx.capture_codegen_flags]
        if section_flags:
            header = header.rstrip("\n") + " " + " ".join(section_flags) + "\n"
        if ctx.capture_header is None:
            ctx.asm_out.write(header)
            ctx.capture_header = header
        elif ctx.capture_header != header:
            raise ValueError("captured functions require the same RUN options")
    if isinstance(value, MIFunction):
        write_mir(ctx, state, value)
    else:
        ctx.asm_out.write(str(value))


def selected_stages(
    ctx: CGContext, *, mir: bool = False
) -> tuple[Stage[StageContext], ...]:
    stages = pipeline_stages()
    selectors = stage_specifiers(stages)
    if ctx.run_passes is not None:
        return tuple(stages[selectors.index(name)] for name in ctx.run_passes)
    start = ctx.start_before or ctx.start_after
    if start is not None:
        return stages[selectors.index(start) + (ctx.start_after is not None) :]
    # A header or explicit CLI option selects passes; MIR has no resume state.
    return () if mir else stages


def cg_mir(ctx: CGContext, function: MIFunction, function_number: int = 0) -> None:
    """Run requested stages on parsed MIR and print the verified result, or
    the assembly if the stages end in emission. `function_number` is the
    function's position in its file, which local labels take."""
    llvm_setup_dunder_str()
    mir_setup_dunder_str(print_context)
    stages = selected_stages(ctx, mir=True)
    pipeline = pipeline_stages()
    abi_plan_index = next(
        i for i, stage in enumerate(pipeline) if stage.name == pass_name(plan_x86_abi)
    )
    first_stage_index = pipeline.index(stages[0]) if stages else -1
    function.phase_stages = PHASE_STAGES
    if stages and (ctx.start_before or ctx.start_after):
        # A capture resumes with the last completed milestone. Selection
        # replaces generic MIR and ends the guarantees on it.
        for stage in reversed(pipeline[:first_stage_index]):
            if stage.function is x86_select_instructions:
                break
            if stage.phase is not None:
                function.generic_phase = stage.phase
                break
    check_mir(function, "after parsing")
    if (
        stages
        and first_stage_index > abi_plan_index
        and function.abi_plan is None
        and any(
            operation.name.namespace == "generic"
            for block in function
            for operation in block
        )
    ):
        plan_x86_abi(function)
    assert function.module is not None
    state = StageContext(
        ctx,
        ctx.pass_context,
        partial(_emit_function, ctx),
        None,
        function.module,
        configured_policy(
            ctx, replace(function_policy(function), object_format=ctx.object_format)
        ),
        function,
        function_number=function_number,
        footer=False,
    )
    function.policy = state.policy
    if not _run_stages(ctx, state, stages):
        return
    if not state.emitted:
        write_mir(ctx, state, state.mir())


def _pass_name_argument(value: str) -> str:
    base, separator, occurrence = value.partition("@")
    name = _pass_specifier(base)
    if not isinstance(name, str) or name == "*":
        raise argparse.ArgumentTypeError("expected a pass name")
    if separator:
        count = sum(stage.name == name for stage in pipeline_stages())
        if not occurrence.isdecimal() or not 1 <= int(occurrence) <= count:
            raise argparse.ArgumentTypeError(
                f"invalid occurrence '{occurrence}' for '{name}' (expected 1..{count})"
            )
        if int(occurrence) != 1:
            return f"{name}@{int(occurrence)}"
    return name


# Analyses `--print-analysis` runs on MIR it prints, by name.
ANALYSES: dict[str, Analysis] = {
    "x86.unwind.cfi_rows": cfi_notes,
    "x86.lsda.exception_table": exception_table_notes,
    "regalloc.liveness": liveness_notes,
    "regalloc.pressure": x86_pressure_notes,
    "regalloc.loops": loops_notes,
    "regalloc.flow": x86_flow_notes,
    "regalloc.state": state_notes,
    "cfg.frequency": frequency_notes,
    "cfg.dominators": dominator_notes,
    "cfg.postdominators": postdominator_notes,
}


def _analysis_list(value: str) -> tuple[str, ...]:
    names = tuple(name for name in value.split(",") if name)
    for name in names:
        if name not in ANALYSES:
            raise argparse.ArgumentTypeError(
                f"unknown analysis '{name}' (known: {', '.join(ANALYSES)})"
            )
    return names


def _reparse_list(value: str) -> tuple[str, ...]:
    if value == "all":
        return ("all",)
    return _pass_list(value)


def _pass_list(value: str) -> tuple[str, ...]:
    return tuple(_pass_name_argument(name) for name in value.split(",") if name)


PASS_ALIASES = {
    "combine": pass_name(x86_combine),
    "placement": pass_name(x86_place_operations),
    "schedule": pass_name(x86_schedule),
    "critical-edges": pass_name(x86_split_critical_edges),
    "regalloc": pass_name(x86_allocate_registers),
    "frame": pass_name(x86_layout_frame),
}


def _pass_specifier(value: str) -> str | int:
    """Resolve qualified names, unambiguous leaf names, aliases, or indexes."""
    if value.isdecimal():
        return int(value)
    if value == "*":
        return value
    names = {stage.name for stage in pipeline_stages()}
    name = PASS_ALIASES.get(value, value)
    if name in names:
        return name
    matches = [name for name in names if name.rsplit(".", 1)[-1] == value]
    if len(matches) == 1:
        return matches[0]
    raise argparse.ArgumentTypeError(f"unknown pass '{value}' (use --list-passes)")


def _header_options(text: str) -> list[str]:
    """A RUN header contains driver options, never a shell command."""
    headers = [
        line.removeprefix("// RUN:").strip()
        for line in text.splitlines()
        if line.startswith("// RUN:")
    ]
    if not headers:
        return []
    if len(headers) != 1:
        raise ValueError("expected at most one // RUN: header")
    options = shlex.split(headers[0])
    forbidden = {
        "--output",
        "--capture",
        "--capture-to-end",
        "--capture-data",
        "--check",
        "--update",
        "--list-passes",
        "--help",
        "--debug",
        "--preamble",
        "--postamble",
    }
    if any(
        (
            not option.startswith("--")
            and option
            not in (
                "-function-sections",
                "-data-sections",
                "-unique-section-names=false",
            )
            and not capture_codegen_argument(option)
        )
        or option.split("=", 1)[0] in forbidden
        for option in options
    ):
        raise ValueError("RUN headers accept driver options in --name=value form")
    return options


def _debug_symbol(symbol_names: Mapping[str, str], name: str) -> str:
    return symbol_names.get(name, name)


def _emit_module(
    ctx: CGContext,
    module: Module,
    defined: Collection[str],
    globals_: list[GlobalValue] | None = None,
) -> None:
    """Write what follows the functions: the data the exception tables refer
    to, the module's globals, by default all it has, and the directives of
    the functions it only declares, those not named in `defined`."""
    if not ctx.emitted:
        x86_emit_module_preamble(ctx.asm_out, module, intel=ctx.intel_asm)
    _mark_output(ctx, None)
    if ctx.module_exceptions is not None:
        x86_emit_exception_data(
            ctx.asm_out,
            ctx.module_exceptions,
            ctx.symbol_names,
            object_format=ctx.object_format,
        )
    x86_emit_globals(
        ctx.asm_out,
        list(module.globals) if globals_ is None else globals_,
        ctx.symbol_names,
        object_format=ctx.object_format,
        data_layout=module.data_layout,
        module=module,
        declarations=[f for f in module.functions if f.name not in defined],
        sections=ctx.elf_sections,
        use_ctors=ctx.use_ctors,
    )
    if ctx.debug is not None:
        ctx.debug.finish(ctx.asm_out)
    if ctx.addrsig is not None:
        emit_addrsig(ctx.asm_out, ctx.addrsig, ctx.symbol_names)


def _check_output_blocks(
    path: Path,
    text: str,
    actual: str,
    args: argparse.Namespace,
    marks: list[tuple[str | None, int]] | None = None,
) -> None:
    """Compare or replace the output blocks of a test.

    Both verify every requested pass first. A failed check leaves the file it
    would have written next to the test as `FILE.mi.err`.
    """
    error_path = path.with_name(path.name + ".err")
    parts = {"preamble": args.preamble, "postamble": args.postamble}
    try:
        test = read_test_file(text)
        # Assembly does not scan as MIR: the driver notes where each part
        # starts.
        output = split_marked_output(actual, marks) if marks else split_output(actual)
        if args.update:
            updated = update_text(test, output, **parts)
            if updated == text:
                return
            sys.stdout.writelines(
                check_text(test, output, str(path), str(path), **parts, updating=True)
            )
            temporary = path.with_name(path.name + ".tmp")
            temporary.write_text(updated, encoding="utf-8", errors="surrogateescape")
            temporary.replace(path)
            sys.stdout.write(f"{path}: updated\n")
            return
        problems = check_text(test, output, str(path), str(error_path), **parts)
        if not problems:
            error_path.unlink(missing_ok=True)
            return
        defined = {function.span.name for function in test.functions}
        output.functions = {
            name: lines for name, lines in output.functions.items() if name in defined
        }
        error_path.write_text(
            update_text(test, output, **parts),
            encoding="utf-8",
            errors="surrogateescape",
        )
    except OutputBlockError as error:
        sys.stderr.write(f"{path}: {error}\n")
        sys.exit(1)
    sys.stdout.writelines(problems)
    sys.stdout.write(f"{path}: output differs; see {error_path} or use --update\n")
    sys.exit(1)


def _with_dwarf_dump(output: str, marks: list[tuple[str | None, int]]) -> str:
    """`output` with the module's part replaced by the dump of the DWARF in
    the object that `as` makes of all of it."""
    starts = [offset for name, offset in marks if name is None]
    start = starts[-1] if starts else len(output)
    assembler = shutil.which("as")
    if assembler is None:
        sys.exit("--dwarf-dump needs the GNU assembler `as` on PATH")
    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory) / "out.s"
        target = Path(directory) / "out.o"
        source.write_text(
            output, encoding="utf-8", errors="surrogateescape", newline="\n"
        )
        result = subprocess.run(
            [assembler, "--64", "-o", str(target), str(source)],
            capture_output=True,
            text=True,
            check=False,
        )
        if result.returncode != 0:
            sys.exit(f"--dwarf-dump: as failed:\n{result.stderr}")
        dump = dump_object(target.read_bytes())
    return output[:start] + dump


# Names that stand for an open descriptor rather than a file: following
# them leads to whatever the descriptor has open, which must be written
# through the descriptor, not replaced by name.
_DESCRIPTOR_PATH = re.compile(
    r"/dev/(?:std(?P<std>in|out|err)|fd/(?P<fd>\d+))"
    r"|/proc/(?P<process>self|thread-self|\d+)(?:/task/\d+)?/fd/(?P<number>\d+)"
)
_STANDARD_DESCRIPTORS = {"in": 0, "out": 1, "err": 2}

# As many links as the kernel follows in one lookup.
_MAX_LINKS = 40


def _through_descriptor(path: str) -> int | str | None:
    """The descriptor `path` names, directly or through symbolic links:
    its number if it is one of this process's, which is written through so
    that what others write to it stays in order (a group of commands
    redirected to one file); the path for another process's; None if
    `path` names no descriptor. Decided link by link before realpath()
    would follow one into the file behind the descriptor. Directories along
    the way are resolved first: none of them stands for a descriptor."""
    current = os.path.abspath(path)
    for _ in range(_MAX_LINKS):
        directory, name = os.path.split(current)
        current = os.path.join(os.path.realpath(directory), name)
        match = _DESCRIPTOR_PATH.fullmatch(current)
        if match is not None:
            if match["std"] is not None:
                return _STANDARD_DESCRIPTORS[match["std"]]
            if match["fd"] is not None:
                return int(match["fd"])
            if match["process"] not in ("self", "thread-self", str(os.getpid())):
                return path
            return int(match["number"])
        if not os.path.islink(current):
            return None
        current = os.path.join(os.path.dirname(current), os.readlink(current))
        current = os.path.normpath(current)
    return None


@contextmanager
def _replacement(path: str) -> Iterator[int | str]:
    """Where to write what replaces the file at `path`: a descriptor of a
    temporary file in the target's directory, renamed over the target once
    the block completes and removed if it raises, `SystemExit` too; or
    `path` itself if the target is no regular file (/dev/null, a pipe) or
    is reached through a descriptor (/dev/stdout, /dev/fd/1, also through a
    link to one): that writes to what the descriptor has open, even a
    regular file behind a redirect, and through a duplicate of the
    descriptor where it is this process's, at its offset. The temporary file
    gets the mode a plain open() would give, and a symbolic link keeps
    pointing at the new file."""
    descriptor = _through_descriptor(path)
    if isinstance(descriptor, int):
        # A duplicate, which closing the stream leaves the original open.
        yield os.dup(descriptor)
        return
    if descriptor is not None:
        yield descriptor
        return
    target = os.path.realpath(path)
    try:
        status: os.stat_result | None = os.stat(target)
    except FileNotFoundError:
        status = None
    if status is not None and not stat.S_ISREG(status.st_mode):
        yield path
        return
    directory, name = os.path.split(target)
    descriptor, temporary = tempfile.mkstemp(
        dir=directory, prefix=f".{name}.", suffix=".tmp"
    )
    try:
        if status is not None:
            os.fchmod(descriptor, stat.S_IMODE(status.st_mode))
        else:
            umask = os.umask(0)
            os.umask(umask)
            os.fchmod(descriptor, 0o666 & ~umask)
        yield descriptor
        os.replace(temporary, target)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise


@contextmanager
def replaced_file(path: str) -> Iterator[TextIO]:
    """A text stream that replaces the file at `path` only once the block
    completes (`_replacement()`), in UTF-8 with surrogate escapes for the
    bytes LLVM names carry."""
    with (
        _replacement(path) as file,
        open(
            file, "w", encoding="utf-8", errors="surrogateescape", newline="\n"
        ) as stream,
    ):
        yield stream


@contextmanager
def replaced_binary_file(path: str) -> Iterator[BinaryIO]:
    """A binary stream that replaces the file at `path` only once the block
    completes (`_replacement()`)."""
    with _replacement(path) as file, open(file, "wb") as stream:
        yield stream


def _write_output(
    ctx: CGContext, args: argparse.Namespace, path: Path, text: str, asm_lines: str
) -> None:
    """Pass on the output collected in `ctx.asm_out`: with `asm_lines`
    "body" as the view asm_body() gives, compared with the test's output
    blocks or written into them with --check or --update, else to --output.
    Output written straight to --output is already there."""
    if args.stack_usage_file is not None:
        assert ctx.stack_usage is not None
        try:
            with replaced_binary_file(args.stack_usage_file) as stream:
                stream.write(b"".join(ctx.stack_usage))
        except OSError as error:
            sys.exit(f"error: cannot write stack usage file: {error}")
    if not isinstance(ctx.asm_out, StringIO):
        return
    output, marks = ctx.asm_out.getvalue(), ctx.output_marks
    if args.dwarf_dump:
        output = _with_dwarf_dump(output, marks)
    if asm_lines == "body":
        output, marks = asm_body(output, marks)
    if args.check or args.update:
        _check_output_blocks(path, text, output, args, marks)
    elif args.output == "-":
        sys.stdout.write(output)
    else:
        with replaced_file(args.output) as stream:
            stream.write(output)


def _rewrite_limit_argument(text: str) -> tuple[str, int]:
    name, separator, count = text.partition("=")
    if not name or not separator or not count.isdecimal():
        raise argparse.ArgumentTypeError(f"expected RULE=N, got {text!r}")
    return name, int(count)


@contextmanager
def _watched_rewrites(args: argparse.Namespace) -> Iterator[None]:
    """Watch the rewrite runners as the options ask, and report after a
    compilation that came to its end."""
    if not (args.check_rewrites or args.rewrite_statistics or args.rewrite_limit):
        yield
        return
    debug = RewriteDebug(check=args.check_rewrites, limits=dict(args.rewrite_limit))
    with rewrite_debugging(debug):
        yield
    if args.rewrite_statistics:
        print_rewrite_statistics(debug, sys.stderr)
    print_rewrite_limits(debug, sys.stderr)


# Analyses recurse along the values of a program: a description of a sum in
# `llvm_analysis/recurrence.py` takes four frames per merge it goes through, and
# generated serializers have hundreds of merges in a row. Calls between Python
# functions take no C stack since Python 3.12, so the limit is only there to
# stop a recursion without end.
RECURSION_LIMIT = 100_000


def main(argv: list[str] | None = None) -> None:
    """Run the driver on `argv`, or on the command line without one.

    Failures raise `SystemExit`, as from the command line.
    """
    sys.setrecursionlimit(max(sys.getrecursionlimit(), RECURSION_LIMIT))
    if argv is None:
        argv = sys.argv[1:]
    parser = argparse.ArgumentParser()
    parser.add_argument("llvm_ir", nargs="?")
    parser.add_argument("--list-passes", action="store_true")
    parser.add_argument(
        "--check",
        action="store_true",
        help="compare MIR test output with the output block after each function",
    )
    parser.add_argument(
        "--update",
        action="store_true",
        help="rewrite the MIR test's output blocks in place",
    )
    parser.add_argument(
        "--preamble",
        action="store_true",
        help="with --check/--update, also track the output before the first "
        "function where the test has no preamble block yet",
    )
    parser.add_argument(
        "--postamble",
        action="store_true",
        help="with --check/--update, also track the output after the last "
        "function where the test has no postamble block yet",
    )
    parser.add_argument(
        "--capture",
        action="store_true",
        help="write the RUN header that resumes the captured .mi output",
    )
    parser.add_argument(
        "--capture-to-end",
        action="store_true",
        help="with --capture, resume with the rest of the pipeline, emission "
        "included, rather than the next pass",
    )
    parser.add_argument(
        "--run-pass",
        type=_pass_list,
        metavar="NAME[,NAME]",
        help="run exactly these passes; NAME@N selects occurrence N (one-based)",
    )
    parser.add_argument(
        "--asm",
        choices=("body", "full"),
        help="which assembly lines to write: full (the default for LLVM "
        "input), or body (for MIR input), leaving out .text, .globl, "
        ".p2align, .type, .size and .Lfunc_end lines",
    )
    parser.add_argument(
        "--strip-debug-info",
        action="store_true",
        help="remove the LLVM input's debug information before compiling: the "
        "code must come out the same (doc/debug_info.md)",
    )
    parser.add_argument(
        "--dwarf-dump",
        action="store_true",
        help="assemble the output with `as` and write the module's DWARF as "
        "a normalized DIE tree, with the verifier's errors, in place of the "
        "module's assembly (doc/debug_info.md)",
    )
    parser.add_argument(
        "--split-dwarf-file",
        metavar="NAME",
        help="write split DWARF: a skeleton unit naming NAME (DW_AT_dwo_name) "
        "and the rest in .dwo sections of the same assembly, which the "
        "assembler moves to the .dwo file (doc/debug_info.md)",
    )
    parser.add_argument(
        "--split-dwarf-output",
        metavar="PATH",
        help="where the assembler is to write the .dwo file; accepted for "
        "LLVM's interface, never recorded, and nothing is written there",
    )
    parser.add_argument(
        "--capture-data",
        choices=("referenced", "all"),
        default="referenced",
        help="which globals the data block of a capture holds",
    )
    parser.add_argument(
        "--reparse-after",
        type=_reparse_list,
        metavar="NAME[,NAME]|all",
        help="print and parse back the MIR after these passes, then go on",
    )
    parser.add_argument(
        "--print-analysis",
        type=_analysis_list,
        metavar="NAME[,NAME]",
        help="print what these analyses say about the printed MIR, as comments",
    )
    starts = parser.add_mutually_exclusive_group()
    starts.add_argument("--start-before", type=_pass_name_argument)
    starts.add_argument("--start-after", type=_pass_name_argument)
    parser.add_argument("-v", "--verbose", default=False, action="store_true")
    parser.add_argument("-d", "--debug", metavar="MODULE", default=[], action="append")
    parser.add_argument("-o", "--output", default="-")
    parser.add_argument(
        "--function",
        metavar="NAME",
        action="append",
        help="compile only this LLVM function name (without @); repeat to select more",
    )
    parser.add_argument(
        "--object-format",
        choices=("auto", *(format.value for format in ObjectFormat)),
        default="auto",
        help="assembly/object format (default: infer Mach-O from the target triple)",
    )
    parser.add_argument(
        "--verify-each",
        default=verify_each_default(),
        action="store_true",
        help="fully verify MIR and cached analyses after every pass "
        "(default with LLPARSE_VERIFY_EACH=1)",
    )
    parser.add_argument(
        "--check-regalloc",
        default=False,
        action="store_true",
        help="check that register allocation preserves value flow (slow)",
    )
    parser.add_argument(
        "--check-rewrites",
        default=False,
        action="store_true",
        help="check after every rewrite rule call that a declining rule left "
        "the function alone and an accepting one changed it (slow: a walk of "
        "the function per call; isel/rewrite_debug.py)",
    )
    parser.add_argument(
        "--rewrite-statistics",
        default=False,
        action="store_true",
        help="report the applications and calls of each rewrite rule to stderr",
    )
    parser.add_argument(
        "--rewrite-limit",
        action="append",
        type=_rewrite_limit_argument,
        default=[],
        metavar="RULE=N",
        help="let the rewrite rule RULE (an R_* constant, or a callback's "
        "name) apply N times and skip it from then on, 0 switching it off; "
        "reports its last application to stderr; repeat for more rules",
    )
    parser.add_argument(
        "--stop-after",
        metavar="PASS_OR_INDEX",
        type=_pass_specifier,
        help="end after this pass and write verified MIR",
    )
    parser.add_argument(
        "--stop-before",
        metavar="PASS_OR_INDEX",
        type=_pass_specifier,
        help="end before this pass and write its input IR",
    )
    for option, when in (("--print-before", "before"), ("--print-after", "after")):
        parser.add_argument(
            option,
            metavar="PASS_OR_INDEX",
            type=_pass_specifier,
            action="append",
            default=[],
            help=f"print IR to stderr {when} this pass (repeatable)",
        )
    parser.add_argument(
        "--x86-isel-am-protect",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="protect pointer values from address-mode folding (default: on)",
    )
    parser.add_argument(
        "--x86-isel-am-latency-folds",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="fold shared pointer sums into latency-critical loads of their "
        "block in loops (default: on, off when optimizing for size)",
    )
    parser.add_argument(
        "--loop-latency-order",
        action=argparse.BooleanOptionalAction,
        default=None,
        help="order the bodies of innermost one-block loops by earliest start "
        "after register allocation (default: on when tuning for Zen 5)",
    )
    parser.add_argument(
        "--x86-stack-argument-homes",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="load stack arguments where they are needed, so that allocation "
        "recreates them from their incoming slots (default: off)",
    )
    parser.add_argument(
        "--scheduler",
        choices=("current", "pressure"),
        default="pressure",
        help="block scheduler (default: pressure, which reorders the current "
        "scheduler's result by register pressure; current stops there)",
    )
    parser.add_argument(
        "--carry-loop-invariants",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="keep the invariants a loop has room for in registers of their "
        "own through it (regalloc/loop_invariants.py; default: on)",
    )
    parser.add_argument(
        "--regalloc-experiment",
        action="append",
        choices=sorted(REGALLOC_EXPERIMENTS),
        default=[],
        metavar="NAME",
        help="enable a default-off allocator alternative; "
        'repeatable (doc/regalloc.md, "Experiments"): '
        + ", ".join(sorted(REGALLOC_EXPERIMENTS)),
    )
    parser.add_argument(
        "--stack-coloring",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="share frame space between noninterfering private slots (default: on)",
    )
    parser.add_argument(
        "--register-pressure",
        action="store_true",
        help="report block/function register pressure before allocation to "
        "stderr, and what the pressure scheduler did",
    )
    parser.add_argument(
        "--disambiguation",
        choices=tuple(DISAMBIGUATION_CHOICES),
        default="all",
        help="the proofs memory queries may use to tell a store from a load's "
        "bytes: all, same-base distances only, distinct objects only, or none "
        "(doc/memory_disambiguation.md)",
    )
    parser.add_argument(
        "--serial-state",
        dest="parallel_loads",
        action="store_false",
        help="keep ordinary loads on a serial state chain for comparison",
    )
    parser.add_argument(
        "--constant-load-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="detach safe loads of local constant globals from memory state",
    )
    parser.add_argument(
        "--pure-call-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="detach speculatable memory-free calls from memory state",
    )
    parser.add_argument(
        "--safe-div-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="detach integer divisions proved unable to trap",
    )
    parser.add_argument(
        "--fixed-alloca-state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="omit state dependencies from fixed-size entry allocas",
    )
    parser.add_argument(
        "--transparent-intrinsics",
        dest="no_code_intrinsic_state",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="omit state dependencies from selected no-code intrinsics",
    )
    parser.add_argument(
        "--llvm-intrinsic-attributes",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="replace the function attributes of intrinsic declarations "
        "with those LLVM gives them, as LLVM's reader does; by default only "
        "an intrinsic declared without attributes takes them",
    )
    parser.add_argument(
        "--parallel-read-calls",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="group eligible read-only and target intrinsic calls with ordinary loads",
    )
    parser.add_argument(
        "--no-select-diamonds",
        dest="select_diamonds",
        action="store_false",
        help="keep selects branchless for comparison",
    )
    parser.add_argument(
        "--fp80-stack-regions",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="retain profitable shared extended values on the x87 stack",
    )
    parser.add_argument(
        "--carried-readers-unreached",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="leave a reader of a loop-carried value that its next value "
        "depends on to the register-need order where putting it first would "
        "leave more values waiting than a register bank holds (default: on)",
    )
    parser.add_argument(
        "--reassociate",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="reassociate scheduled integer sums for the critical path (default: on)",
    )
    parser.add_argument(
        "--reassociate-lengthen",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="also reassociate where a register stays busy longer, if the "
        "block's register pressure still fits (default: on)",
    )
    parser.add_argument(
        "--no-cmov-conversion",
        dest="cmov_conversion",
        action="store_false",
        help="keep every cmov instead of branching in hot loops",
    )
    parser.add_argument(
        "--no-merge-blocks",
        dest="merge_blocks",
        action="store_false",
        help="keep every copy of blocks that emit the same instructions",
    )
    parser.add_argument(
        "--layout-ties",
        choices=[ties.value for ties in LayoutTies],
        default=LayoutTies.LADDERS.value,
        help="which edge of a branch block layout lets fall through on a "
        "frequency tie: the one not taken except for the next test of an "
        "else-if ladder (ladders, the default), always the one not taken (the "
        "rule before 2026-11-30), the taken one, or that in simple diamonds too",
    )
    parser.add_argument(
        "--line-run-rounds",
        type=int,
        metavar="N",
        help="keep a hot innermost loop within its fetch lines only where it "
        "runs at least N rounds per fall-through into it (default 5)",
    )
    parser.add_argument(
        "--line-run-entry-jump",
        type=int,
        metavar="MIN",
        help="jump over a line run's padding on a fall-through only where "
        "the fetch-line directive may add at least MIN bytes beyond the "
        "block's own alignment, else fall through it; 0 jumps wherever "
        "it pads; -1 (default) drops the fetch-line directive of a row "
        "entered by falling through",
    )
    parser.add_argument(
        "--no-prologue-spill-pushes",
        dest="prologue_spill_pushes",
        action="store_false",
        help="store spills at the top of the frame's setup block instead of "
        "pushing them",
    )
    parser.add_argument(
        "--compact-frame",
        action="store_true",
        help="push spills at the frame setup only where the frame keeps its "
        "size: not those whose slot stack coloring shares",
    )
    parser.add_argument(
        "--relocation-model",
        choices=("pic", "static"),
        default="pic",
        help="use small-model absolute addressing for ELF in static mode",
    )
    parser.add_argument(
        "--enable-tlsdesc",
        dest="tls_descriptors",
        action="store_true",
        help="reach thread-local variables through TLS descriptors where "
        "__tls_get_addr would be called (-mtls-dialect=gnu2)",
    )
    parser.add_argument(
        "--early-tail-duplication",
        type=int,
        metavar="N",
        help="copy blocks that return, of at most N instructions, into their "
        "predecessors before register allocation (0: none)",
    )
    parser.add_argument(
        "--tail-duplication",
        type=int,
        metavar="N",
        help="copy blocks that return, of at most N instructions with the "
        "epilogue, into the predecessors jumping there (0: none)",
    )
    parser.add_argument(
        "--branch-tail-duplication",
        type=int,
        metavar="N",
        help="after layout, copy blocks in loops that end in a "
        "conditional branch, of at most N instructions, into the frequent "
        "predecessors jumping there (0: none)",
    )
    parser.add_argument(
        "--common-tails",
        type=int,
        metavar="N",
        help="share N or more instructions that blocks end in, the "
        "terminator included (0: none, 1 is raised to 2)",
    )
    parser.add_argument(
        "--common-tail-frequency",
        type=float,
        metavar="F",
        help="only blocks that run at most F times per call jump to a shared tail",
    )
    parser.add_argument(
        "--early-tail-duplication-frame-frequency",
        type=float,
        metavar="F",
        help="in functions with calls, copy blocks that return only into "
        "predecessors running at least F times per call (0: all)",
    )
    parser.add_argument(
        "--regalloc-cost",
        action="store_true",
        help="report estimated instruction costs before/after regalloc to stderr",
    )
    parser.add_argument(
        "--demand-placement",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="enable experimental code splitting with demand placement (default: off)",
    )
    parser.add_argument(
        "--merge-equal-arguments",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="after placement's CSE, replace block arguments that hold what "
        "another value holds on every edge (default: on)",
    )
    parser.add_argument(
        "--no-place-fold",
        dest="disabled_place_folds",
        action="append",
        choices=PLACE_FOLDS,
        default=[],
        help="leave out one of the load folds after placement; repeatable",
    )
    parser.add_argument(
        "--no-flag-reuse",
        action="store_true",
        help="compare against zero with `test` even where the instruction "
        "computing the value set the flags already",
    )
    parser.add_argument(
        "--emit-cost",
        action="store_true",
        help="report costs after block layout, including stack adjustments, to stderr",
    )
    add_section_arguments(parser)
    add_codegen_arguments(parser)
    args = parser.parse_args(argv)
    if args.list_passes:
        print("\n".join(stage_specifiers(pipeline_stages())))
        return
    if args.llvm_ir is None:
        parser.error("an input file is required")
    text = Path(args.llvm_ir).read_text(encoding="utf-8", errors="surrogateescape")
    try:
        header = _header_options(text)
    except ValueError as error:
        parser.error(str(error))
    if args.run_pass is not None or args.start_before or args.start_after:
        header = [
            option
            for option in header
            if option.split("=", 1)[0]
            not in ("--run-pass", "--start-before", "--start-after")
        ]
    if header:
        args = parser.parse_args([*header, *argv])
    if error := codegen_argument_error(args):
        parser.exit(1, f"{parser.prog}: error: {error}\n")
    if args.stop_before == "*" or args.stop_after == "*":
        parser.error("'*' is only supported by the print options")
    if (args.preamble or args.postamble) and not (args.check or args.update):
        parser.error("--preamble/--postamble require --check or --update")
    if (args.check or args.update) and args.output != "-":
        parser.error("--check/--update cannot be combined with --output")
    if args.capture and args.stop_before is None and args.stop_after is None:
        parser.error("--capture requires --stop-before or --stop-after")
    if args.no_flag_reuse:
        x86_isel.REUSE_FLAGS = False

    for d in args.debug:
        try:
            module = importlib.import_module(d)
        except Exception:
            stderr.write(f"Warning: Could not import module {d}\n")
            continue
        if hasattr(module, "DEBUG"):
            module.DEBUG = True  # ty: ignore[unresolved-attribute]
        else:
            stderr.write(f"Warning: Module {d} has no DEBUG variable\n")

    llvm_ir = args.llvm_ir
    if Path(llvm_ir).suffix == ".mir":
        parser.error(
            f"{llvm_ir}: .mir is reserved for LLVM MIR; rename llparse MIR "
            "text files to .mi"
        )
    mir_module: MIModule | None = None
    first_line = next(
        (
            line.strip()
            for line in text.splitlines()
            if line.strip() and not line.lstrip().startswith("//")
        ),
        "",
    )
    if (
        Path(llvm_ir).suffix == ".mi"
        or first_line.startswith("func ")
        or (
            Path(llvm_ir).suffix != ".ll"
            and any(line.lstrip().startswith("func @") for line in text.splitlines())
        )
    ):
        try:
            mir_module = parse_mir(StringIO(text))
        except ParseError as error:
            sys.stderr.write(f"{llvm_ir}: {error}\n")
            sys.exit(1)
        # The module output of emission comes from the module's data.
        llvm_module = (
            mir_module.data
            if mir_module.data is not None
            else Module("mir", target_triple=mir_module.target.triple.encode())
        )
    else:
        errors: list[str] = []
        llvm_module = parse(
            StringIO(text),
            resolve_target=resolve_target,
            llvm_intrinsic_attributes=args.llvm_intrinsic_attributes,
            errors=errors,
        )
        if llvm_module is None:
            # Name the cause last too, where a caller that keeps only the
            # last line (scripts/bench.py) finds it.
            if len(errors) > 1:
                sys.stderr.write(f"{len(errors)} errors, the first: {errors[0]}\n")
            sys.exit(1)
        if args.strip_debug_info:
            strip_debug_info(llvm_module)
    if args.run_pass is not None and (args.start_before or args.start_after):
        parser.error("--run-pass cannot be combined with --start-before/--start-after")
    if mir_module is None and (args.start_before or args.start_after):
        parser.error("--start-before/--start-after require MIR input")

    selected_functions = set(args.function) if args.function is not None else None
    if selected_functions is not None:
        definitions = (
            {f.name for f in mir_module.functions}
            if mir_module is not None
            else {f.name for f in llvm_module.functions if f}
        )
        missing = selected_functions - definitions
        if missing:
            parser.error(
                "function definitions not found: " + ", ".join(sorted(missing))
            )

    if (args.check or args.update) and mir_module is None:
        parser.error("--check/--update require MIR input")
    asm_lines = args.asm or ("body" if mir_module is not None else "full")
    # Inline asm and names carry arbitrary LLVM bytes through the text emitter
    # as UTF-8 with surrogate escapes. Restore those bytes at the output.
    if isinstance(sys.stdout, TextIOWrapper):
        sys.stdout.reconfigure(encoding="utf-8", errors="surrogateescape", newline="\n")
    # Output blocks are compared, and the lines that frame each function's
    # assembly left out, once all of it is there.
    if args.check or args.update or asm_lines == "body" or args.dwarf_dump:
        asm_out = StringIO()
    elif args.output == "-":
        asm_out = sys.stdout
    else:
        asm_out = None

    print_after = ["*"] if args.verbose else args.print_after
    # Streamed function by function, and in place only once all is written.
    with (
        replaced_file(args.output) if asm_out is None else asm_out as asm_out,
        _watched_rewrites(args),
    ):
        object_format = (
            recommended_object_format(llvm_module.target_triple)
            if args.object_format == "auto"
            else ObjectFormat(args.object_format)
        )
        section_options = SectionOptions(
            functions=args.function_sections,
            data=args.data_sections,
            unique_names=args.unique_section_names == "true",
            nozero_bss=args.nozero_initialized_in_bss,
            separate_named=args.separate_named_sections,
        )
        if section_options.enabled and object_format is not ObjectFormat.ELF:
            parser.error("section layout options require an ELF target")
        if object_format is not ObjectFormat.ELF and any(
            (args.addrsig, args.stack_size_section, args.use_ctors)
        ):
            parser.exit(
                1,
                f"{parser.prog}: error: specified codegen flags require ELF\n",
            )
        llvm_module.name_unnamed_globals()
        addrsig = None
        if args.addrsig:
            if mir_module is None:
                addrsig = address_significant_symbols(llvm_module)
            else:
                addrsig = mir_module.addrsig
                if addrsig is None:
                    addrsig = address_significant_symbols(
                        llvm_module, mir_symbol_uses(mir_module)
                    )
                    mir_module.addrsig = addrsig
        symbol_names = global_symbol_names(
            llvm_module.globals, x86_assembly_format(object_format)
        )
        cg_context = CGContext(
            asm_out,
            symbol_names,
            object_format,
            elf_sections=(
                ELFSections(
                    section_options,
                    retained_names(llvm_module),
                )
                if section_options.enabled
                else None
            ),
            section_options=section_options,
            addrsig=addrsig,
            capture_codegen_flags=tuple(codegen_arguments(args)),
            stack_sizes=StackSizeSections() if args.stack_size_section else None,
            stack_usage=[] if args.stack_usage_file is not None else None,
            input_name=llvm_ir,
            use_ctors=args.use_ctors,
            intel_asm=args.x86_asm_syntax == "intel",
            align_loops=args.align_loops or 0,
            capture=args.capture,
            strip_definitions=True,
            module_exceptions=ModuleExceptions(),
            run_passes=args.run_pass,
            reparse_after=args.reparse_after,
            capture_all_data=args.capture_data == "all",
            capture_to_end=args.capture_to_end,
            print_analyses=args.print_analysis or (),
            start_before=args.start_before,
            start_after=args.start_after,
            demand_placement=args.demand_placement,
            merge_equal_arguments=args.merge_equal_arguments,
            disabled_place_folds=frozenset(args.disabled_place_folds),
            carry_loop_invariants=args.carry_loop_invariants,
            regalloc_experiments=frozenset(args.regalloc_experiment),
            fp80_stack_regions=args.fp80_stack_regions,
            scheduler=args.scheduler,
            parallel_loads=args.parallel_loads,
            disambiguation=DISAMBIGUATION_CHOICES[args.disambiguation],
            constant_load_state=args.constant_load_state,
            pure_call_state=args.pure_call_state,
            safe_div_state=args.safe_div_state,
            fixed_alloca_state=args.fixed_alloca_state,
            no_code_intrinsic_state=args.no_code_intrinsic_state,
            parallel_read_calls=args.parallel_read_calls,
            select_diamonds=args.select_diamonds,
            x86_isel_am_protect=args.x86_isel_am_protect,
            x86_isel_am_latency_folds=args.x86_isel_am_latency_folds,
            loop_latency_order=args.loop_latency_order,
            x86_stack_argument_homes=args.x86_stack_argument_homes,
            cmov_conversion=args.cmov_conversion,
            merge_blocks=args.merge_blocks,
            layout_ties=LayoutTies(args.layout_ties),
            line_run_rounds=args.line_run_rounds,
            line_run_entry_jump=args.line_run_entry_jump,
            trap_unreachable=args.trap_unreachable,
            prologue_spill_pushes=args.prologue_spill_pushes,
            compact_frame=args.compact_frame,
            reassociate=args.reassociate,
            reassociate_lengthen=args.reassociate_lengthen,
            carried_readers_unreached=args.carried_readers_unreached,
            tls_descriptors=args.tls_descriptors,
            static_relocation=args.relocation_model == "static",
            early_tail_duplication=args.early_tail_duplication,
            tail_duplication=args.tail_duplication,
            branch_tail_duplication=args.branch_tail_duplication,
            early_tail_duplication_frame_frequency=(
                args.early_tail_duplication_frame_frequency
            ),
            common_tails=args.common_tails,
            common_tail_frequency=args.common_tail_frequency,
            stack_coloring=args.stack_coloring,
            pass_context=PassRunContext(
                print_out=sys.stderr,
                stop_after=args.stop_after
                if isinstance(args.stop_after, str)
                else None,
                stop_before=args.stop_before
                if isinstance(args.stop_before, str)
                else None,
                stop_after_index=args.stop_after
                if isinstance(args.stop_after, int)
                else None,
                stop_before_index=args.stop_before
                if isinstance(args.stop_before, int)
                else None,
                print_before=[
                    name for name in args.print_before if isinstance(name, str)
                ],
                print_after=[name for name in print_after if isinstance(name, str)],
                print_before_index=[
                    index for index in args.print_before if isinstance(index, int)
                ],
                print_after_index=[
                    index for index in print_after if isinstance(index, int)
                ],
            ),
            regalloc_cost_out=sys.stderr if args.regalloc_cost else None,
            emit_cost_out=sys.stderr if args.emit_cost else None,
            register_pressure_out=sys.stderr if args.register_pressure else None,
            schedule_statistics=(
                PressureScheduleStatistics()
                if args.register_pressure and args.scheduler == "pressure"
                else None
            ),
            check_regalloc=args.check_regalloc,
            verify_each=args.verify_each,
        )
        if object_format is ObjectFormat.ELF:
            try:
                cg_context.debug = ModuleDebug.create(
                    llvm_module,
                    X86DebugTarget(partial(_debug_symbol, symbol_names)),
                    split_dwarf_file=(
                        os.fsencode(args.split_dwarf_file)
                        if args.split_dwarf_file is not None
                        else None
                    ),
                )
            except UnsupportedDebugInfoError as error:
                parser.error(str(error))
        if mir_module is not None:
            # Selection replaces a function in the module with its result.
            for number, function in enumerate(list(mir_module.functions)):
                if selected_functions is None or function.name in selected_functions:
                    cg_mir(cg_context, function, number)
            if cg_context.emitted or (
                not mir_module.functions
                and (llvm_module.module_asm or args.addrsig)
                and args.stop_before is None
                and args.stop_after is None
                and any(
                    stage.function is x86_emit_function
                    for stage in selected_stages(cg_context, mir=True)
                )
            ):
                _emit_module(
                    cg_context, llvm_module, {f.name for f in mir_module.functions}
                )
            _write_output(cg_context, args, Path(llvm_ir), text, asm_lines)
            return
        module_globals = list(llvm_module.globals)
        # Before code generation drops the bodies.
        defined = {f.name for f in llvm_module.functions if f}
        cg_context.data_definitions = [
            f
            for f in llvm_module.functions
            if f and (selected_functions is None or f.name in selected_functions)
        ]
        function_number = 0
        for llvm_function in llvm_module.functions:
            if not llvm_function:
                continue
            if selected_functions is None or llvm_function.name in selected_functions:
                cg_function(cg_context, llvm_function, function_number, footer=False)
            function_number += 1
        if cg_context.emitted or (
            args.stop_after is None
            and args.stop_before is None
            and args.run_pass is None
        ):
            _emit_module(
                cg_context,
                llvm_module,
                defined,
                module_globals,
            )
        _write_output(cg_context, args, Path(llvm_ir), text, asm_lines)


if __name__ == "__main__":
    try:
        main()
    except (InvalidKeywordError, InlineAsmRefusedError) as error:
        sys.exit(f"error: {error}")
