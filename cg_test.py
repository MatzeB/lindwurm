#!/usr/bin/env python3
"""Compile through generic MIR, legalization, x86 selection and machine passes.

Every phase is independently printable, and every MIR result is verified.
Stop options can inspect LLVM preparation, generic MIR, and selected MIR.
"""

from __future__ import annotations

import argparse
import importlib
import re
import shlex
import sys
from collections.abc import Callable, Collection
from dataclasses import dataclass, field, replace
from functools import partial
from io import StringIO
from pathlib import Path
from sys import stderr
from typing import Literal, TextIO

import x86.isel as x86_isel
from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
)
from analysis.function_cost import (
    FunctionCost,
    estimate_function_cost,
    print_cost_comparison,
)
from analysis.register_pressure import RegisterPressure, print_register_pressure
from graph.loops import compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from ir.verify import context_str, print_verify_errors
from isel.cse import cse_constants
from isel.generic_rewrite import rewrite_generic_mir
from isel.infinite_loops import end_infinite_loops
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.lower_memops import lower_memory_intrinsics
from isel.masked_memory import expand_masked_memory
from isel.memcmp import expand_memcmp
from isel.partial_libcalls import partially_inline_libcalls
from isel.tail_returns import duplicate_returns_for_tail_calls
from isel.unread_loads import remove_unread_loads
from isel.wide_integers import lower_wide_integers
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.globals import GlobalValue
from llvm_ir.globals import GlobalVariable as LLVMGlobalVariable
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat, recommended_object_format
from llvm_ir.transform import strip_definition
from llvm_parse.parser import parse
from llvm_print.print import DataPrinter
from llvm_print.print import setup_dunder_str as llvm_setup_dunder_str
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from mir.mitarget import MITarget
from mir.module_data import data_block, llvm_references
from mir.notes import Analysis, NotesPrinter
from mir.output_blocks import (
    OutputBlockError,
    check_text,
    read_test_file,
    split_marked_output,
    split_output,
    update_text,
)
from mir.parse import ParseError
from mir.print import function_dialects, print_target
from mir.print import print_file as print_mir_file
from mir.print import print_function as print_mir_function
from mir.print import setup_dunder_str as mir_setup_dunder_str
from mir.verify import MIVerifyContext, check_function
from passes.run import (
    PassPipelineStopped,
    PassRunContext,
    boundary_selected,
    pass_name,
    run_named_pass,
    run_pass,
    run_pass_transform,
)
from regalloc.check import (
    ValueFlowSnapshot,
    check_value_flow,
    snapshot_value_flow,
)
from regalloc.regalloc import REGALLOC_EXPERIMENTS
from scheduler.block_layout import layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from x86.cmov_conversion import x86_convert_cmovs
from x86.combine import x86_combine
from x86.cost import X86CostModel, estimate_layout_cost
from x86.emit import (
    function_comdat_group,
    name_unnamed_globals,
    x86_emit_exception_data,
    x86_emit_function,
    x86_symbol_names,
)
from x86.emit_data import DEFAULT_DATA_LAYOUT, x86_emit_globals
from x86.false_dependencies import x86_break_false_dependencies
from x86.frame import x86_layout_frame
from x86.gen.features import X86Feature
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.branch_conditions import split_x86_conditions
from x86.isel.legalize import (
    X86_SCALAR_LEGALIZATION,
    X86_WIDE_INTEGERS,
    prune_constant_pool,
)
from x86.isel.lower_generic import lower_x86_mir, x86_fast_sqrt
from x86.isel.lower_selects import lower_x86_selects
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.memops import (
    masked_memory_legality,
    memcmp_policy,
    memory_lowering_policy,
)
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.late_combine import x86_late_combine
from x86.lsda import ModuleExceptions, exception_table_notes
from x86.macro_fusion import X86MacroFusion
from x86.parse import parse_mir
from x86.passes import (
    x86_calls_itself,
    x86_duplicate_jump_targets,
    x86_duplicate_return_blocks,
    x86_place_operations,
    x86_schedule,
    x86_split_critical_edges,
)
from x86.policy import X86Policy, function_policy, policy_attribute, x86_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import VALUE_FLOW_HOOKS, x86_allocate_registers
from x86.register_pressure import x86_register_pressure
from x86.setcc import widen_setcc
from x86.stack_ssa import x86_reconstruct_stack_contents
from x86.strength_reduction import x86_strength_reduce
from x86.target_info import effective_target
from x86.unwind import cfi_notes
from x86.vzeroupper import x86_insert_vzeroupper


@dataclass(slots=True)
class CGContext:
    """Codegen configuration with pass hooks registered once for all functions."""

    asm_out: TextIO
    symbol_names: dict[str, str]
    object_format: ObjectFormat = ObjectFormat.ELF
    pass_context: PassRunContext = field(default_factory=PassRunContext, repr=False)
    regalloc_cost_out: TextIO | None = None
    emit_cost_out: TextIO | None = None
    # Optional numeric snapshots for tools that compare costs without parsing
    # the human-readable report. Each entry is (before, after) allocation.
    regalloc_costs: dict[str, tuple[FunctionCost, FunctionCost]] | None = None
    demand_placement: bool = False
    regalloc: Literal["current", "two-phase"] = "current"
    carry_loop_invariants: bool = True
    # Default-off allocator alternatives (doc/regalloc.md, "Experiments").
    regalloc_experiments: frozenset[str] = frozenset()
    scheduler: Literal["current", "pressure"] = "pressure"
    count_clobbers: bool = False
    parallel_loads: bool = True
    constant_load_state: bool = True
    pure_call_state: bool = True
    safe_div_state: bool = True
    fixed_alloca_state: bool = True
    no_code_intrinsic_state: bool = True
    parallel_read_calls: bool = True
    select_diamonds: bool = True
    x86_isel_am_protect: bool = True
    cmov_conversion: bool = True
    fp80_stack_regions: bool = True
    tls_descriptors: bool = False
    early_tail_duplication: int | None = None
    tail_duplication: int | None = None
    early_tail_duplication_frame_frequency: float | None = None
    stack_coloring: bool = True
    register_pressure_out: TextIO | None = None
    register_pressures: dict[str, RegisterPressure] | None = None
    # Check that allocation preserved value flow (regalloc/check.py).
    capture: bool = False
    # Whether llvm2mir leaves the LLVM function a declaration. The command
    # line does; callers that compile a function more than once do not.
    strip_definitions: bool = False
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
    # Whether the running stage's result is verified with the next one's
    # (`Stage.verified`), and the passes whose results wait for that.
    defer_verification: bool = field(default=False, init=False)
    unverified: list[str] = field(default_factory=list, init=False, repr=False)
    # "full" writes all of a function's assembly, "body" leaves out the
    # lines that frame it (--asm).
    asm_lines: str = "full"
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
    start_before: str | None = None
    start_after: str | None = None
    check_regalloc: bool = False
    value_flow: ValueFlowSnapshot | None = field(default=None, repr=False)

    def __post_init__(self) -> None:
        ctx = self.pass_context
        if self.verify:
            ctx.hooks_before.append(partial(verify_before_printing, self))
            ctx.hooks_after.insert(0, partial(verify_mir, self))
        if self.check_regalloc:
            ctx.hooks_before.append(partial(before_value_flow, self))
            ctx.hooks_after.insert(1, partial(after_value_flow, self))
        if self.regalloc_cost_out is not None or self.regalloc_costs is not None:
            cost_ctx = _RegallocCostContext(self, X86CostModel())
            ctx.hooks_before.append(partial(before_regalloc, cost_ctx))
            ctx.hooks_after.append(partial(after_regalloc, cost_ctx))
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


def check_mir(function: MIFunction, where: str) -> None:
    """Verify `function`, and exit with the errors if it fails."""
    verify_ctx = MIVerifyContext()
    with context_str(verify_ctx, where):
        check_function(verify_ctx, function)
    if print_verify_errors(verify_ctx, "Function check failed:"):
        sys.exit(1)


def verify_mir(
    ctx: CGContext, run_ctx: PassRunContext, name: str, value: object
) -> None:
    """Verify a MIR pass result before printing or honoring a stop request.
    Within a merged pass, leave it to the result of the last stage unless
    this boundary prints or stops."""
    if not isinstance(value, MIFunction):
        return
    if ctx.defer_verification and not boundary_selected(
        run_ctx, run_ctx.pass_index, name, after=True
    ):
        ctx.unverified.append(name)
        return
    ctx.unverified.append(name)
    verify_deferred(ctx, value)


def verify_deferred(ctx: CGContext, value: object) -> None:
    """Verify the result that the passes of `ctx.unverified` left."""
    if not ctx.unverified:
        return
    where = f"after {', '.join(ctx.unverified)}"
    ctx.unverified.clear()
    if isinstance(value, MIFunction):
        check_mir(value, where)


def verify_before_printing(
    ctx: CGContext, run_ctx: PassRunContext, name: str, value: object
) -> None:
    """Verify a result left for later before the next pass runs on it, if
    that pass printed it first."""
    if ctx.unverified and boundary_selected(
        run_ctx, run_ctx.pass_index, name, after=False
    ):
        verify_deferred(ctx, value)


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


@dataclass(slots=True)
class _RegallocCostContext:
    """Reusable reporting state holding a snapshot across one allocation pass."""

    codegen: CGContext = field(repr=False)
    cost_model: X86CostModel
    before_cost: FunctionCost | None = field(default=None, repr=False)
    frequencies: BlockFrequencyInfo[Block] | None = field(default=None, repr=False)


def before_regalloc(
    ctx: _RegallocCostContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(x86_allocate_registers):
        return
    assert isinstance(value, MIFunction)
    loops = compute_loopinfo(value.entry(), predecessor_blocks, successor_blocks)
    probabilities = mir_branch_probabilities(loops)
    ctx.frequencies = compute_block_frequencies(loops, probabilities)
    ctx.before_cost = estimate_function_cost(value, ctx.frequencies, ctx.cost_model)


def after_regalloc(
    ctx: _RegallocCostContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(x86_allocate_registers):
        return
    assert isinstance(value, MIFunction)
    assert ctx.frequencies is not None and ctx.before_cost is not None
    after_cost = estimate_function_cost(value, ctx.frequencies, ctx.cost_model)
    if ctx.codegen.regalloc_costs is not None:
        ctx.codegen.regalloc_costs[value.name] = (ctx.before_cost, after_cost)
    if ctx.codegen.regalloc_cost_out is not None:
        print_cost_comparison(
            value.name,
            ctx.before_cost,
            after_cost,
            ctx.codegen.regalloc_cost_out,
        )
    ctx.before_cost = None
    ctx.frequencies = None


def after_block_layout(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(layout_blocks):
        return
    assert isinstance(value, MIFunction)
    out = ctx.emit_cost_out
    assert out is not None
    cost = estimate_layout_cost(value, fp80_stack_regions=ctx.fp80_stack_regions)
    out.write(f"Function cost after block layout for {value.name} (heuristic units):\n")
    out.write(f"  static: {cost.static:.3f}\n")
    out.write(f"  weighted per entry: {cost.weighted:.3f}\n")
    if cost.capped_blocks:
        out.write(f"  frequency cap applied to {cost.capped_blocks} blocks\n")


@dataclass(slots=True)
class StageContext:
    """Shared configuration and the current IR at a pipeline boundary."""

    codegen: CGContext
    # The LLVM function the stages before llvm2mir work on; None for MIR
    # input, and nothing after llvm2mir reads it.
    source: LLVMFunction | None
    module: MIModule
    policy: X86Policy
    value: LLVMFunction | MIFunction
    # The function's position among the module's definitions, which local
    # labels take, and whether its assembly ends the file.
    function_number: int = 0
    footer: bool = True
    # Whether the emission stage wrote the function's assembly.
    emitted: bool = False

    def llvm(self) -> LLVMFunction:
        assert self.source is not None, "MIR input has no LLVM function"
        return self.source

    @property
    def layout(self) -> DataLayout:
        return self.module.data_layout

    def mir(self) -> MIFunction:
        assert isinstance(self.value, MIFunction)
        return self.value


@dataclass(slots=True, frozen=True)
class Stage:
    name: str
    run: Callable[[StageContext], None]
    # False within a merged pass: the result is verified with the next
    # stage's, unless it is printed or stopped at (doc/passes.md).
    verified: bool = True


def _merged(*stages: Stage) -> tuple[Stage, ...]:
    """Stages run one after the other as before, but verified once, after
    the last: small passes whose own walks cost less than verifying each."""
    return (*(replace(stage, verified=False) for stage in stages[:-1]), stages[-1])


def _stage_x86_strength_reduce(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_strength_reduce,
        state.llvm(),
        state.layout,
        state.policy,
    )


def _stage_llvm2mir(state: StageContext) -> None:
    state.value = run_pass_transform(
        state.codegen.pass_context,
        llvm2mir,
        state.llvm(),
        module=state.module,
        kept_attribute=policy_attribute,
        parallel_loads=state.codegen.parallel_loads,
        constant_load_state=state.codegen.constant_load_state,
        pure_call_state=state.codegen.pure_call_state,
        safe_div_state=state.codegen.safe_div_state,
        fixed_alloca_state=state.codegen.fixed_alloca_state,
        no_code_intrinsic_state=state.codegen.no_code_intrinsic_state,
        parallel_read_calls=state.codegen.parallel_read_calls,
    )
    if state.codegen.strip_definitions:
        # What follows reads MIR: whatever still reaches the LLVM function
        # finds a declaration (doc/mir_self_contained.md).
        strip_definition(state.llvm())


def _stage_end_infinite_loops(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, end_infinite_loops, state.mir())


def _stage_partially_inline_libcalls(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        partially_inline_libcalls,
        state.mir(),
        x86_fast_sqrt,
    )


def _stage_expand_memcmp(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        expand_memcmp,
        state.mir(),
        state.layout,
        memcmp_policy(state.policy),
    )


def _stage_duplicate_returns_for_tail_calls(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, duplicate_returns_for_tail_calls, state.mir())


def _stage_lower_memory_intrinsics(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        lower_memory_intrinsics,
        state.mir(),
        state.layout,
        memory_lowering_policy(state.policy),
        parallel_loads=state.codegen.parallel_loads,
    )


def _stage_expand_masked_memory(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        expand_masked_memory,
        state.mir(),
        state.layout,
        masked_memory_legality(state.policy),
    )


def _stage_legalize_x86_vectors(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        legalize_x86_vectors,
        state.mir(),
        state.layout,
        state.policy,
        parallel_loads=state.codegen.parallel_loads,
    )


def _stage_remove_unread_loads(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, remove_unread_loads, state.mir())


def _stage_cse_constants(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, cse_constants, state.mir())


def _stage_lower_x86_switches(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        lower_x86_switches,
        state.mir(),
        state.layout,
        state.policy,
    )


def _stage_lower_x86_mir(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        lower_x86_mir,
        state.mir(),
        state.layout,
        state.policy,
    )


def _stage_lower_wide_integers(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        lower_wide_integers,
        state.mir(),
        state.layout,
        X86_WIDE_INTEGERS,
        parallel_loads=state.codegen.parallel_loads,
    )


def _stage_rewrite_generic_mir(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        rewrite_generic_mir,
        state.mir(),
        state.layout,
        merge_store_bytes=8,
        combine_access_bytes=8,
        free_narrow_bits=32,
        cheap_factors=(3, 5, 9),
        fold_constant_selects=True,
        extend_loads=True,
        fold_pointer_offsets=True,
    )


def _stage_lower_x86_selects(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, lower_x86_selects, state.mir(), state.policy)


def _stage_split_x86_conditions(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, split_x86_conditions, state.mir())


def _stage_plan_x86_abi(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, plan_x86_abi, state.mir())


def _stage_legalize_scalar_types(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        legalize_scalar_types,
        state.mir(),
        X86_SCALAR_LEGALIZATION,
        state.layout,
    )


def _stage_materialize_x86_abi(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, materialize_x86_abi, state.mir())


def _stage_legalize_scalar_operations(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        legalize_scalar_operations,
        state.mir(),
        X86_SCALAR_LEGALIZATION,
    )


def _stage_x86_select_instructions(state: StageContext) -> None:
    state.value = run_pass_transform(
        state.codegen.pass_context, x86_select_instructions, state.mir(), state.policy
    )
    state.policy = function_policy(state.mir())


def _stage_x86_combine(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, x86_combine, state.mir())


def _stage_x86_split_critical_edges(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, x86_split_critical_edges, state.mir())


def _stage_x86_duplicate_return_blocks(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_duplicate_return_blocks,
        state.mir(),
        state.policy.early_tail_duplication,
        state.policy.early_tail_duplication_frame_frequency,
    )


def _stage_x86_place_operations(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_place_operations,
        state.mir(),
        state.codegen.demand_placement,
    )


def _stage_x86_convert_cmovs(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_convert_cmovs,
        state.mir(),
        state.policy.cmov_conversion,
    )


def _stage_x86_schedule(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_schedule,
        state.mir(),
        state.codegen.scheduler,
        state.policy,
        state.codegen.count_clobbers,
    )


def _stage_widen_setcc(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, widen_setcc, state.mir())


def _stage_x86_allocate_registers(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_allocate_registers,
        state.mir(),
        state.policy,
        state.codegen.regalloc,
        state.codegen.carry_loop_invariants,
        state.codegen.regalloc_experiments,
    )


def _stage_x86_reconstruct_stack_contents(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, x86_reconstruct_stack_contents, state.mir())


def _stage_hoist_edge_moves(state: StageContext) -> None:
    fusion = X86MacroFusion(state.policy.features)
    run_pass(
        state.codegen.pass_context,
        hoist_edge_moves,
        state.mir(),
        should_schedule_adjacent=fusion.should_schedule_adjacent
        if fusion.enabled
        else None,
    )


def _stage_x86_late_combine(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, x86_late_combine, state.mir(), state.policy)


def _stage_x86_layout_frame(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_layout_frame,
        state.mir(),
        state.policy,
        stack_coloring=state.codegen.stack_coloring,
    )


def _stage_x86_prologue_epilogue(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context, x86_prologue_epilogue, state.mir(), state.policy
    )


def _stage_x86_duplicate_return_blocks_late(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_duplicate_return_blocks,
        state.mir(),
        state.policy.tail_duplication,
    )


def _stage_x86_insert_vzeroupper(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, x86_insert_vzeroupper, state.mir())


def _stage_layout_blocks(state: StageContext) -> None:
    function = state.mir()
    run_pass(
        state.codegen.pass_context,
        layout_blocks,
        function,
        state.policy.loop_alignment,
        partial(x86_calls_itself, function),
    )


def _stage_x86_duplicate_jump_targets(state: StageContext) -> None:
    run_pass(
        state.codegen.pass_context,
        x86_duplicate_jump_targets,
        state.mir(),
        state.policy.tail_duplication,
    )


def _stage_x86_break_false_dependencies(state: StageContext) -> None:
    run_pass(state.codegen.pass_context, x86_break_false_dependencies, state.mir())


def pipeline_stages() -> tuple[Stage, ...]:
    """Ordered, named stages; repeated passes retain their normal hook names."""
    return (
        Stage(pass_name(x86_strength_reduce), _stage_x86_strength_reduce),
        Stage(pass_name(llvm2mir), _stage_llvm2mir),
        *_merged(
            Stage(pass_name(end_infinite_loops), _stage_end_infinite_loops),
            Stage(
                pass_name(partially_inline_libcalls), _stage_partially_inline_libcalls
            ),
            Stage(pass_name(expand_memcmp), _stage_expand_memcmp),
            Stage(
                pass_name(duplicate_returns_for_tail_calls),
                _stage_duplicate_returns_for_tail_calls,
            ),
            Stage(pass_name(lower_memory_intrinsics), _stage_lower_memory_intrinsics),
            Stage(pass_name(expand_masked_memory), _stage_expand_masked_memory),
        ),
        Stage(pass_name(legalize_x86_vectors), _stage_legalize_x86_vectors),
        *_merged(
            Stage(pass_name(remove_unread_loads), _stage_remove_unread_loads),
            Stage(pass_name(cse_constants), _stage_cse_constants),
        ),
        Stage(pass_name(lower_x86_switches), _stage_lower_x86_switches),
        *_merged(
            Stage(pass_name(lower_x86_mir), _stage_lower_x86_mir),
            Stage(pass_name(rewrite_generic_mir), _stage_rewrite_generic_mir),
            Stage(pass_name(lower_wide_integers), _stage_lower_wide_integers),
            Stage(pass_name(lower_x86_selects), _stage_lower_x86_selects),
            Stage(pass_name(split_x86_conditions), _stage_split_x86_conditions),
        ),
        *_merged(
            Stage(pass_name(plan_x86_abi), _stage_plan_x86_abi),
            Stage(pass_name(legalize_scalar_types), _stage_legalize_scalar_types),
            Stage(pass_name(materialize_x86_abi), _stage_materialize_x86_abi),
            Stage(
                pass_name(legalize_scalar_operations),
                _stage_legalize_scalar_operations,
            ),
        ),
        Stage(pass_name(x86_select_instructions), _stage_x86_select_instructions),
        Stage(pass_name(x86_combine), _stage_x86_combine),
        Stage(pass_name(x86_split_critical_edges), _stage_x86_split_critical_edges),
        Stage(
            pass_name(x86_duplicate_return_blocks), _stage_x86_duplicate_return_blocks
        ),
        Stage(pass_name(x86_place_operations), _stage_x86_place_operations),
        Stage(pass_name(x86_convert_cmovs), _stage_x86_convert_cmovs),
        Stage(pass_name(x86_schedule), _stage_x86_schedule),
        Stage(pass_name(widen_setcc), _stage_widen_setcc),
        Stage(pass_name(x86_allocate_registers), _stage_x86_allocate_registers),
        Stage(
            pass_name(x86_reconstruct_stack_contents),
            _stage_x86_reconstruct_stack_contents,
        ),
        Stage(pass_name(hoist_edge_moves), _stage_hoist_edge_moves),
        *_merged(
            Stage(pass_name(x86_layout_frame), _stage_x86_layout_frame),
            Stage(pass_name(x86_prologue_epilogue), _stage_x86_prologue_epilogue),
        ),
        *_merged(
            Stage(pass_name(x86_late_combine), _stage_x86_late_combine),
            Stage(
                pass_name(x86_duplicate_return_blocks),
                _stage_x86_duplicate_return_blocks_late,
            ),
            Stage(pass_name(x86_insert_vzeroupper), _stage_x86_insert_vzeroupper),
            Stage(pass_name(layout_blocks), _stage_layout_blocks),
            Stage(
                pass_name(x86_duplicate_jump_targets),
                _stage_x86_duplicate_jump_targets,
            ),
            Stage(
                pass_name(x86_break_false_dependencies),
                _stage_x86_break_false_dependencies,
            ),
        ),
        Stage(pass_name(x86_emit_function), _stage_x86_emit_function),
    )


def configured_policy(ctx: CGContext, policy: X86Policy) -> X86Policy:
    """Apply explicit driver policy overrides to LLVM or captured MIR input."""

    if not ctx.x86_isel_am_protect:
        policy = replace(policy, isel_am_protect=False)
    if not ctx.select_diamonds:
        policy = replace(policy, select_diamonds=False)
    if not ctx.cmov_conversion:
        policy = replace(policy, cmov_conversion=False)
    if ctx.tls_descriptors:
        policy = replace(policy, tls_descriptors=True)
    if ctx.early_tail_duplication is not None:
        policy = replace(policy, early_tail_duplication=ctx.early_tail_duplication)
    if ctx.tail_duplication is not None:
        policy = replace(policy, tail_duplication=ctx.tail_duplication)
    if ctx.early_tail_duplication_frame_frequency is not None:
        policy = replace(
            policy,
            early_tail_duplication_frame_frequency=(
                ctx.early_tail_duplication_frame_frequency
            ),
        )
    return policy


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
    policy = configured_policy(
        ctx, replace(x86_policy(llvm_function), object_format=ctx.object_format)
    )
    module = _mir_module(ctx, llvm_function.parent)
    state = StageContext(
        ctx,
        llvm_function,
        module,
        policy,
        llvm_function,
        function_number=function_number,
        footer=footer,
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
            effective_target(llvm_module.target_triple, llvm_module.data_layout),
            data=llvm_module,
        )
        ctx.mir_module_source = llvm_module
    return ctx.mir_module


def _maybe_reparse(ctx: CGContext, state: StageContext, stage: Stage) -> None:
    """Continue with the function as its MIR text reads back, if the driver
    was asked to after `stage` (`--reparse-after`): the check that MIR holds
    what the remaining passes need (doc/mir_self_contained.md)."""
    pipeline = pipeline_stages()
    index = pipeline.index(stage)
    selectors = ctx.reparse_after
    assert selectors is not None
    if "all" not in selectors and stage_specifiers(pipeline)[index] not in selectors:
        return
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
    assert old.module is not None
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


def _run_stages(ctx: CGContext, state: StageContext, stages: tuple[Stage, ...]) -> bool:
    """Run `stages`, and verify what a merged pass ended them with; write
    the IR and return False if the pipeline stopped."""
    last_index = 0
    try:
        for current_index, stage in enumerate(stages):
            last_index = current_index
            ctx.defer_verification = not stage.verified
            stage.run(state)
            if ctx.reparse_after is not None and isinstance(state.value, MIFunction):
                _maybe_reparse(ctx, state, stage)
    except PassPipelineStopped as stopped:
        verify_deferred(ctx, stopped.value)
        write_stopped(state, stopped.value, stages, last_index)
        return False
    except BaseException:
        ctx.unverified.clear()
        raise
    finally:
        ctx.defer_verification = False
    verify_deferred(ctx, state.value)
    return True


def _run_function(ctx: CGContext, state: StageContext) -> None:
    if not _run_stages(ctx, state, selected_stages(ctx)):
        return
    if state.emitted:
        return
    if isinstance(state.value, MIFunction):
        write_mir(state, state.value)
    else:
        ctx.asm_out.write(str(state.value))


# The lines that frame a function's assembly, which `--asm=body` leaves out:
# its section, symbol and alignment directives, not the indented ones that
# align blocks.
_FRAME_LINE = re.compile(r"\.(text|globl|p2align|type|size)\b|\.Lfunc_end\d+:$")


def _stage_x86_emit_function(state: StageContext) -> None:
    run_named_pass(
        state.codegen.pass_context,
        x86_emit_function,
        state.mir(),
        partial(_emit_function, state),
    )


def _emit_function(state: StageContext) -> None:
    """Write the function's assembly, and its constant pool after it."""
    ctx = state.codegen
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
    ctx.symbol_names.update(x86_symbol_names(constant_pool, ctx.object_format))
    out = StringIO()
    x86_emit_function(
        out,
        function.name,
        function,
        function_number=state.function_number,
        linkage=declaration.linkage,
        symbol_names=ctx.symbol_names,
        alignment=policy.function_alignment,
        object_format=ctx.object_format,
        visibility=declaration.visibility,
        avx=X86Feature.FeatureAVX in policy.features,
        rtlib_use_got=policy.rtlib_use_got,
        unwind_table=policy.unwind_table,
        module_exceptions=ctx.module_exceptions,
        comdat=function_comdat_group(declaration),
        footer=state.footer,
        fp80_stack_regions=ctx.fp80_stack_regions,
    )
    if constant_pool:
        x86_emit_globals(
            out,
            constant_pool,
            ctx.symbol_names,
            object_format=ctx.object_format,
            data_layout=state.layout,
            footer=False,
        )
    text = out.getvalue()
    if ctx.asm_lines == "body":
        text = "".join(
            line for line in text.splitlines(True) if not _FRAME_LINE.match(line)
        )
    _mark_output(ctx, function.name)
    ctx.asm_out.write(text)
    state.emitted = True
    ctx.emitted = True


def _mark_output(ctx: CGContext, name: str | None) -> None:
    """Note where the output of function `name`, or with None the module's,
    starts, for output blocks of assembly, which do not scan as MIR."""
    if isinstance(ctx.asm_out, StringIO):
        ctx.output_marks.append((name, ctx.asm_out.tell()))


def write_mir(state: StageContext, function: MIFunction) -> None:
    ctx = state.codegen
    target = state.module.target
    out = print_context(ctx.asm_out)
    if ctx.output_target is None:
        print_target(out, target)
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
            out.write(data_block(state.module, printer=ctx.data_printer, extra=extra))
        out.write(data_block(state.module, [function], ctx.data_printer))
    # Functions are written as they are done, so a dialect is imported where
    # one first needs it.
    used = function_dialects(function)
    for dialect, alias in (("generic", "g"), ("x86", "x")):
        if dialect in used and dialect not in ctx.output_dialects:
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
    state: StageContext, value: object, stages: tuple[Stage, ...], index: int
) -> None:
    ctx = state.codegen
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
            pipeline = pipeline_stages()
            resume_index = next(
                i
                for i, stage in enumerate(pipeline)
                if stage.run is stages[following].run
            )
            selector = stage_specifiers(pipeline)[resume_index]
        header = (
            f"// RUN: --start-before={selector}\n"
            if ctx.capture_to_end and selector
            else f"// RUN: --run-pass={selector}\n"
        )
        if ctx.capture_header is None:
            ctx.asm_out.write(header)
            ctx.capture_header = header
        elif ctx.capture_header != header:
            raise ValueError("captured functions require the same RUN options")
    if isinstance(value, MIFunction):
        write_mir(state, value)
    else:
        ctx.asm_out.write(str(value))


def stage_specifiers(stages: tuple[Stage, ...]) -> tuple[str, ...]:
    """Name repeated stages with a one-based occurrence suffix."""
    counts: dict[str, int] = {}
    result = []
    for stage in stages:
        occurrence = counts.get(stage.name, 0) + 1
        counts[stage.name] = occurrence
        result.append(stage.name if occurrence == 1 else f"{stage.name}@{occurrence}")
    return tuple(result)


def selected_stages(ctx: CGContext, *, mir: bool = False) -> tuple[Stage, ...]:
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
    check_mir(function, "after parsing")
    stages = selected_stages(ctx, mir=True)
    pipeline = pipeline_stages()
    abi_plan_index = next(
        i for i, stage in enumerate(pipeline) if stage.name == pass_name(plan_x86_abi)
    )
    first_stage_index = pipeline.index(stages[0]) if stages else -1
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
        None,
        function.module,
        configured_policy(ctx, function_policy(function)),
        function,
        function_number=function_number,
        footer=False,
    )
    function.policy = state.policy
    if not _run_stages(ctx, state, stages):
        return
    if not state.emitted:
        write_mir(state, state.mir())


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
        not option.startswith("--") or option.split("=", 1)[0] in forbidden
        for option in options
    ):
        raise ValueError("RUN headers accept driver options in --name=value form")
    return options


def _emit_module(
    ctx: CGContext,
    module: Module,
    defined: Collection[str],
    globals_: list[GlobalValue] | None = None,
) -> None:
    """Write what follows the functions: the data the exception tables refer
    to, the module's globals, by default all it has, and the directives of
    the functions it only declares, those not named in `defined`."""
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
        data_layout=DataLayout(module.data_layout or DEFAULT_DATA_LAYOUT),
        declarations=[f for f in module.functions if f.name not in defined],
    )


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
            temporary.write_text(updated, encoding="utf-8")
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
        error_path.write_text(update_text(test, output, **parts), encoding="utf-8")
    except OutputBlockError as error:
        sys.stderr.write(f"{path}: {error}\n")
        sys.exit(1)
    sys.stdout.writelines(problems)
    sys.stdout.write(f"{path}: output differs; see {error_path} or use --update\n")
    sys.exit(1)


def main(argv: list[str] | None = None) -> None:
    """Run the driver on `argv`, or on the command line without one.

    Failures raise `SystemExit`, as from the command line.
    """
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
        "--check-regalloc",
        default=False,
        action="store_true",
        help="check that register allocation preserves value flow (slow)",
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
        "--regalloc",
        choices=("current", "two-phase"),
        default="current",
        help="register allocator (default: current; two-phase is experimental)",
    )
    parser.add_argument(
        "--x86-isel-am-protect",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="protect pointer values from address-mode folding (default: on)",
    )
    parser.add_argument(
        "--scheduler",
        choices=("current", "pressure"),
        default="pressure",
        help="block scheduler (default: pressure, which reorders the current "
        "scheduler's result by register pressure; current stops there)",
    )
    parser.add_argument(
        "--sethi-ullman-clobbers",
        action="store_true",
        help="experimental: count calls and every register result in the "
        "normal scheduler's register need (doc/scheduling.md)",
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
        help="report block/function GPR and XMM pressure before allocation to stderr",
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
        "--parallel-read-calls",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="group speculatable read-only calls with ordinary loads",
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
        "--no-cmov-conversion",
        dest="cmov_conversion",
        action="store_false",
        help="keep every cmov instead of branching in hot loops",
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
        help="copy joins that return, of at most N instructions, into their "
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
        "--early-tail-duplication-frame-frequency",
        type=float,
        metavar="F",
        help="in functions with calls, copy joins that return only into "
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
    args = parser.parse_args(argv)
    if args.list_passes:
        print("\n".join(stage_specifiers(pipeline_stages())))
        return
    if args.llvm_ir is None:
        parser.error("an input file is required")
    text = Path(args.llvm_ir).read_text(encoding="utf-8")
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
        llvm_module = parse(StringIO(text))
        if llvm_module is None:
            sys.exit(1)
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
    if args.check or args.update:
        asm_out = StringIO()
    elif args.output == "-":
        asm_out = sys.stdout
    else:
        asm_out = open(args.output, "w", encoding="utf-8")  # noqa: SIM115

    print_after = ["*"] if args.verbose else args.print_after
    with asm_out:
        object_format = (
            recommended_object_format(llvm_module.target_triple)
            if args.object_format == "auto"
            else ObjectFormat(args.object_format)
        )
        name_unnamed_globals(llvm_module.globals)
        symbol_names = x86_symbol_names(llvm_module.globals, object_format)
        cg_context = CGContext(
            asm_out,
            symbol_names,
            object_format,
            capture=args.capture,
            strip_definitions=True,
            module_exceptions=ModuleExceptions(),
            run_passes=args.run_pass,
            reparse_after=args.reparse_after,
            asm_lines=args.asm or ("body" if mir_module is not None else "full"),
            capture_all_data=args.capture_data == "all",
            capture_to_end=args.capture_to_end,
            print_analyses=args.print_analysis or (),
            start_before=args.start_before,
            start_after=args.start_after,
            demand_placement=args.demand_placement,
            regalloc=args.regalloc,
            carry_loop_invariants=args.carry_loop_invariants,
            regalloc_experiments=frozenset(args.regalloc_experiment),
            fp80_stack_regions=args.fp80_stack_regions,
            scheduler=args.scheduler,
            count_clobbers=args.sethi_ullman_clobbers,
            parallel_loads=args.parallel_loads,
            constant_load_state=args.constant_load_state,
            pure_call_state=args.pure_call_state,
            safe_div_state=args.safe_div_state,
            fixed_alloca_state=args.fixed_alloca_state,
            no_code_intrinsic_state=args.no_code_intrinsic_state,
            parallel_read_calls=args.parallel_read_calls,
            select_diamonds=args.select_diamonds,
            x86_isel_am_protect=args.x86_isel_am_protect,
            cmov_conversion=args.cmov_conversion,
            tls_descriptors=args.tls_descriptors,
            early_tail_duplication=args.early_tail_duplication,
            tail_duplication=args.tail_duplication,
            early_tail_duplication_frame_frequency=(
                args.early_tail_duplication_frame_frequency
            ),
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
            check_regalloc=args.check_regalloc,
        )
        if mir_module is not None:
            # Selection replaces a function in the module with its result.
            for number, function in enumerate(list(mir_module.functions)):
                if selected_functions is None or function.name in selected_functions:
                    cg_mir(cg_context, function, number)
            if cg_context.emitted:
                _emit_module(
                    cg_context, llvm_module, {f.name for f in mir_module.functions}
                )
            if args.check or args.update:
                assert isinstance(asm_out, StringIO)
                _check_output_blocks(
                    Path(llvm_ir),
                    text,
                    asm_out.getvalue(),
                    args,
                    cg_context.output_marks,
                )
            return
        module_globals = list(llvm_module.globals)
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
                {f.name for f in llvm_module.functions if f},
                module_globals,
            )


if __name__ == "__main__":
    main()
