"""The x86 backend as the pass driver's compile flow sees it.

`X86_DRIVER` is the `TargetDriver` record of passes/driver.py for x86: the
pipeline, the policies of LLVM and MIR functions, the verifier's
configuration, the observers that --check-regalloc, --regalloc-cost,
--emit-cost and --register-pressure add, the analyses of --print-analysis,
pass aliases, and emission. `X86DriverOptions` are the context's options of
a run, which only these read; `context()` makes a context with them, as
tests and library callers do.
"""

from __future__ import annotations

import argparse
import sys
from collections.abc import Callable, Collection, Iterable
from dataclasses import dataclass, field, fields, replace
from functools import partial
from io import StringIO
from typing import TextIO

from analysis.block_frequency import BlockFrequencyInfo
from analysis.function_cost import (
    FunctionCost,
    estimate_function_cost,
    print_cost_comparison,
)
from analysis.register_pressure import RegisterPressure, print_register_pressure
from asm_emit.addrsig import emit_addrsig
from asm_emit.data import emit_globals
from asm_emit.elf_sections import SectionOptions
from asm_emit.format import (
    function_alignment,
    function_comdat_group,
    global_symbol_names,
)
from asm_emit.stack_metadata import stack_usage_entry, warn_stack_size
from ir.ir import Block
from isel.memory_disambiguate import DISAMBIGUATION_CHOICES
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.globals import GlobalValue
from llvm_ir.globals import GlobalVariable as LLVMGlobalVariable
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat
from mir import analyses
from mir.cfg_analyses import dominator_notes, frequency_notes, postdominator_notes
from mir.mifunction import MIFunction
from mir.mitarget import MITarget
from mir.notes import Analysis
from mir.verify import MIVerifyContext
from passes.driver import CGContext, TargetDriver, mark_output
from passes.run import PassRunContext, pass_name
from passes.stages import AnyStageContext
from regalloc.analyses import liveness_notes, loops_notes, state_notes
from regalloc.check import (
    ValueFlowSnapshot,
    check_value_flow,
    snapshot_value_flow,
)
from scheduler.block_layout import LayoutTies, layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from scheduler.pressure import PressureScheduleStatistics, print_schedule_statistics
from x86 import isel as x86_isel
from x86.available_registers import missing_register_units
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
from x86.frame import x86_layout_frame
from x86.gen.features import X86Feature
from x86.isel.abi_phases import plan_x86_abi
from x86.isel.legalize import X86_SCALAR_LEGALIZATION, prune_constant_pool
from x86.isel.vector_legalize import widest_vector_policy
from x86.lsda import ModuleExceptions, exception_table_notes
from x86.naked import check_naked_body
from x86.parse import parse_mir
from x86.passes import (
    X86PipelineOptions,
    configured_policy,
    pipeline_stages,
    x86_place_operations,
    x86_schedule,
    x86_split_critical_edges,
)
from x86.policy import X86Policy, function_policy, x86_policy
from x86.print import print_context
from x86.regalloc import (
    UNSPILLABLE_REGISTERS,
    VALUE_FLOW_HOOKS,
    x86_allocate_registers,
)
from x86.regalloc_analyses import x86_flow_notes, x86_pressure_notes
from x86.register_pressure import x86_register_pressure
from x86.target_info import effective_target, resolve_module_target
from x86.unwind import cfi_notes


@dataclass(slots=True)
class X86DriverOptions(X86PipelineOptions):
    """The pipeline's options, with what the driver's x86 parts keep for a
    run: assembly syntax, cost and pressure reports, and the module's
    exception tables."""

    intel_asm: bool = False
    fp80_stack_regions: bool = True
    regalloc_cost_out: TextIO | None = None
    emit_cost_out: TextIO | None = None
    register_pressure_out: TextIO | None = None
    register_pressures: dict[str, RegisterPressure] | None = None
    # What the module's exception tables refer to, written at its end.
    module_exceptions: ModuleExceptions | None = None
    # The value flow before allocation, which --check-regalloc compares.
    value_flow: ValueFlowSnapshot | None = field(default=None, repr=False)


def options_of(ctx: CGContext) -> X86DriverOptions:
    options = ctx.options
    assert isinstance(options, X86DriverOptions)
    return options


def _state_policy(state: AnyStageContext) -> X86Policy:
    policy = state.policy
    assert isinstance(policy, X86Policy)
    return policy


_CONTEXT_FIELDS = frozenset(item.name for item in fields(CGContext) if item.init)


def context(*args: object, **keywords: object) -> CGContext:
    """A context for x86, taking the fields of CGContext and of
    X86DriverOptions by name."""
    common = {
        name: value for name, value in keywords.items() if name in _CONTEXT_FIELDS
    }
    options = X86DriverOptions(
        **{  # ty: ignore[invalid-argument-type]
            name: value
            for name, value in keywords.items()
            if name not in _CONTEXT_FIELDS
        }
    )
    ctx = CGContext(
        *args,  # ty: ignore[invalid-argument-type]
        target=X86_DRIVER,
        options=options,
        **common,  # ty: ignore[invalid-argument-type]
    )
    # The pipeline reads it from the options, the flow from the context.
    options.verify_each = ctx.verify_each
    return ctx


def options_from_arguments(
    args: argparse.Namespace, section_options: SectionOptions
) -> X86DriverOptions:
    """The x86 options of a run from the driver's command line."""
    if args.no_flag_reuse:
        x86_isel.REUSE_FLAGS = False
    return X86DriverOptions(
        section_options=section_options,
        intel_asm=args.x86_asm_syntax == "intel",
        align_loops=args.align_loops or 0,
        strip_definitions=True,
        module_exceptions=ModuleExceptions(),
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


def _symbol_names(
    globals_: Iterable[GlobalValue], object_format: ObjectFormat
) -> dict[str, str]:
    return global_symbol_names(globals_, x86_assembly_format(object_format))


def _module_target(module: Module) -> MITarget:
    resolve_module_target(module)
    return effective_target(
        module.target_triple, module.data_layout.specification_bytes
    )


def _llvm_policy(ctx: CGContext, function: LLVMFunction) -> X86Policy:
    policy = configured_policy(
        options_of(ctx), replace(x86_policy(function), object_format=ctx.object_format)
    )
    if policy.naked:
        check_naked_body(function)
    return policy


def _mir_policy(ctx: CGContext, function: MIFunction) -> X86Policy:
    return configured_policy(
        options_of(ctx),
        replace(function_policy(function), object_format=ctx.object_format),
    )


def _naked(policy: object) -> bool:
    assert isinstance(policy, X86Policy)
    return policy.naked


def _verify_context(
    function: MIFunction, full: bool, final_register_classes: bool
) -> MIVerifyContext:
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
    return verify_ctx


def _observe(ctx: CGContext) -> None:
    options = options_of(ctx)
    run = ctx.pass_context
    if options.check_regalloc:
        run.hooks_before.append(partial(before_value_flow, ctx))
        run.hooks_after.insert(1, partial(after_value_flow, ctx))
    if options.regalloc_cost_out is not None:
        run.measurements[x86_allocate_registers] = partial(
            measure_allocation, options.regalloc_cost_out, X86CostModel()
        )
    if options.emit_cost_out is not None:
        run.hooks_after.append(partial(after_block_layout, ctx))
    if (
        options.register_pressure_out is not None
        or options.register_pressures is not None
    ):
        run.hooks_after.append(partial(after_schedule_pressure, ctx))


def after_schedule_pressure(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(x86_schedule):
        return
    assert isinstance(value, MIFunction)
    options = options_of(ctx)
    pressure = x86_register_pressure(value)
    if options.register_pressures is not None:
        options.register_pressures[value.name] = pressure
    if options.register_pressure_out is not None:
        print_register_pressure(value.name, pressure, options.register_pressure_out)
        if options.schedule_statistics is not None:
            print_schedule_statistics(
                value.name, options.schedule_statistics, options.register_pressure_out
            )
            # The pass adds to it; the next function starts from zero.
            options.schedule_statistics = PressureScheduleStatistics()


# The passes whose results preserve the value flow from before allocation.
_VALUE_FLOW_PASSES = (pass_name(x86_allocate_registers), pass_name(hoist_edge_moves))


def before_value_flow(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    if name != pass_name(x86_allocate_registers):
        return
    assert isinstance(value, MIFunction)
    options_of(ctx).value_flow = snapshot_value_flow(value, VALUE_FLOW_HOOKS)


def after_value_flow(
    ctx: CGContext, _run_ctx: PassRunContext, name: str, value: object
) -> None:
    """Check value flow after each pass that keeps it, once verified."""
    if name not in _VALUE_FLOW_PASSES:
        return
    assert isinstance(value, MIFunction)
    options = options_of(ctx)
    snapshot = options.value_flow
    assert snapshot is not None
    errors = check_value_flow(value, snapshot, VALUE_FLOW_HOOKS)
    if name == _VALUE_FLOW_PASSES[-1]:
        options.value_flow = None
    if errors:
        print(f"Value flow check failed after {name} in {value.name}:", file=sys.stderr)
        for error in errors:
            print(f"  {error}", file=sys.stderr)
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
    options = options_of(ctx)
    out = options.emit_cost_out
    assert out is not None
    cost = estimate_layout_cost(
        value,
        am=run_ctx.analyses(value),
        fp80_stack_regions=options.fp80_stack_regions,
    )
    out.write(f"Function cost after block layout for {value.name} (heuristic units):\n")
    out.write(f"  static: {cost.static:.3f}\n")
    out.write(f"  weighted per entry: {cost.weighted:.3f}\n")
    if cost.capped_blocks:
        out.write(f"  frequency cap applied to {cost.capped_blocks} blocks\n")


def _emit_function(ctx: CGContext, state: AnyStageContext) -> None:
    """Write the function's assembly, and its constant pool after it."""
    options = options_of(ctx)
    function = state.mir()
    policy = _state_policy(state)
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
        module_exceptions=options.module_exceptions,
        comdat=function_comdat_group(declaration),
        footer=state.footer,
        fp80_stack_regions=options.fp80_stack_regions,
        debug=ctx.debug,
        line_run_entry_jump=policy.line_run_entry_jump,
        sections=ctx.elf_sections,
        stack_sizes=ctx.stack_sizes,
    )
    if ctx.stack_usage is not None:
        ctx.stack_usage.append(stack_usage_entry(function, ctx.input_name))
    warn_stack_size(sys.stderr, function, policy.warn_stack_size)
    if constant_pool:
        emit_globals(
            out,
            constant_pool,
            ctx.symbol_names,
            format=x86_assembly_format(ctx.object_format),
            data_layout=state.layout,
            footer=False,
            sections=ctx.elf_sections,
            pool_function=declaration,
        )
    if not ctx.emitted:
        x86_emit_module_preamble(
            ctx.asm_out, state.module.data, intel=options.intel_asm
        )
    mark_output(ctx, function.name)
    ctx.asm_out.write(out.getvalue())
    state.emitted = True
    ctx.emitted = True


def _emit_module(
    ctx: CGContext,
    module: Module,
    defined: Collection[str],
    globals_: list[GlobalValue] | None = None,
) -> None:
    """Write what follows the functions: the data the exception tables refer
    to, the module's globals, by default all it has, and the directives of
    the functions it only declares, those not named in `defined`."""
    options = options_of(ctx)
    if not ctx.emitted:
        x86_emit_module_preamble(ctx.asm_out, module, intel=options.intel_asm)
    mark_output(ctx, None)
    if options.module_exceptions is not None:
        x86_emit_exception_data(
            ctx.asm_out,
            options.module_exceptions,
            ctx.symbol_names,
            object_format=ctx.object_format,
        )
    emit_globals(
        ctx.asm_out,
        list(module.globals) if globals_ is None else globals_,
        ctx.symbol_names,
        format=x86_assembly_format(ctx.object_format),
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


def _capture_arguments(ctx: CGContext) -> list[str]:
    options = options_of(ctx)
    flags = ["--relocation-model=static"] if options.static_relocation else []
    return [*flags, *options.section_options.arguments()]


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


PASS_ALIASES = {
    "combine": pass_name(x86_combine),
    "placement": pass_name(x86_place_operations),
    "schedule": pass_name(x86_schedule),
    "critical-edges": pass_name(x86_split_critical_edges),
    "regalloc": pass_name(x86_allocate_registers),
    "frame": pass_name(x86_layout_frame),
}


X86_DRIVER = TargetDriver(
    name="x86",
    options=options_from_arguments,
    symbol_names=_symbol_names,
    debug_target=X86DebugTarget,
    # The record holds the stages with x86's options and policy erased.
    pipeline=pipeline_stages,  # ty: ignore[invalid-argument-type]
    print_context=print_context,
    parse_mir=parse_mir,
    module_target=_module_target,
    llvm_policy=_llvm_policy,
    mir_policy=_mir_policy,
    naked=_naked,
    plan_abi=plan_x86_abi,
    verify_context=_verify_context,
    observe=_observe,
    emit_function=_emit_function,
    emit_module=_emit_module,
    capture_arguments=_capture_arguments,
    pass_aliases=PASS_ALIASES,
    analyses=ANALYSES,
)
