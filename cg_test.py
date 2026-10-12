#!/usr/bin/env python3
"""Compile through generic MIR, legalization, x86 selection and machine passes.

Every phase is independently printable, and every MIR result is verified.
Stop options can inspect LLVM preparation, generic MIR, and selected MIR.
"""

from __future__ import annotations

import argparse
import importlib
import sys
from dataclasses import dataclass, field, replace
from functools import partial
from sys import stderr
from typing import Literal, TextIO

import x86.isel as x86_isel
from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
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
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.lower_memops import lower_memory_intrinsics
from isel.masked_memory import expand_masked_memory
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.globals import GlobalVariable as LLVMGlobalVariable
from llvm_ir.target import ObjectFormat, recommended_object_format
from llvm_parse.parser import parse
from llvm_print.print import setup_dunder_str as llvm_setup_dunder_str
from mir.mifunction import MIFunction
from mir.print import setup_dunder_str as mir_setup_dunder_str
from mir.verify import MIVerifyContext, check_function
from passes.run import (
    PassPipelineStopped,
    PassRunContext,
    pass_name,
    run_pass,
    run_pass_transform,
)
from regalloc.check import (
    ValueFlowSnapshot,
    check_value_flow,
    snapshot_value_flow,
)
from scheduler.block_layout import layout_blocks
from scheduler.edge_moves import hoist_edge_moves
from x86.cmov_conversion import x86_convert_cmovs
from x86.combine import x86_combine
from x86.cost import X86CostModel, estimate_layout_cost
from x86.emit import name_unnamed_globals, x86_emit_function, x86_symbol_names
from x86.emit_data import DEFAULT_DATA_LAYOUT, x86_emit_globals
from x86.false_dependencies import x86_break_false_dependencies
from x86.frame import x86_layout_frame
from x86.gen.features import X86Feature
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.branch_conditions import split_x86_conditions
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lower_selects import lower_x86_selects
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.memops import memory_lowering_policy
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.late_combine import x86_late_combine
from x86.passes import (
    x86_duplicate_return_blocks,
    x86_place_operations,
    x86_schedule,
    x86_split_critical_edges,
)
from x86.policy import function_policy, x86_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.regalloc import VALUE_FLOW_HOOKS, x86_allocate_registers
from x86.register_pressure import x86_register_pressure
from x86.setcc import widen_setcc
from x86.stack_ssa import x86_reconstruct_stack_contents
from x86.strength_reduction import x86_strength_reduce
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
    early_tail_duplication: int | None = None
    tail_duplication: int | None = None
    early_tail_duplication_frame_frequency: float | None = None
    stack_coloring: bool = True
    register_pressure_out: TextIO | None = None
    register_pressures: dict[str, RegisterPressure] | None = None
    # Check that allocation preserved value flow (regalloc/check.py).
    check_regalloc: bool = False
    value_flow: ValueFlowSnapshot | None = field(default=None, repr=False)

    def __post_init__(self) -> None:
        ctx = self.pass_context
        ctx.hooks_after.insert(0, verify_mir)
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


def verify_mir(_ctx: PassRunContext, name: str, value: object) -> None:
    """Verify a MIR pass result before printing or honoring a stop request."""
    if not isinstance(value, MIFunction):
        return
    verify_ctx = MIVerifyContext()
    with context_str(verify_ctx, f"after {name}"):
        check_function(verify_ctx, value)
    if print_verify_errors(verify_ctx, "Function check failed:"):
        sys.exit(1)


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
    probabilities = compute_branch_probabilities(loops, successor_blocks)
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
    cost = estimate_layout_cost(value)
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
    run_ctx = ctx.pass_context
    policy = replace(x86_policy(llvm_function), object_format=ctx.object_format)
    if not ctx.x86_isel_am_protect:
        policy = replace(policy, isel_am_protect=False)
    if not ctx.select_diamonds:
        policy = replace(policy, select_diamonds=False)
    if not ctx.cmov_conversion:
        policy = replace(policy, cmov_conversion=False)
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
    try:
        layout = DataLayout(llvm_function.parent.data_layout or DEFAULT_DATA_LAYOUT)
        run_pass(run_ctx, x86_strength_reduce, llvm_function, layout, policy)
        function = run_pass_transform(
            ctx.pass_context,
            llvm2mir,
            llvm_function,
            parallel_loads=ctx.parallel_loads,
            constant_load_state=ctx.constant_load_state,
            pure_call_state=ctx.pure_call_state,
            safe_div_state=ctx.safe_div_state,
            fixed_alloca_state=ctx.fixed_alloca_state,
            no_code_intrinsic_state=ctx.no_code_intrinsic_state,
            parallel_read_calls=ctx.parallel_read_calls,
        )
        run_pass(
            ctx.pass_context,
            lower_memory_intrinsics,
            function,
            layout,
            memory_lowering_policy(policy),
            parallel_loads=ctx.parallel_loads,
        )
        run_pass(ctx.pass_context, expand_masked_memory, function, layout)
        run_pass(
            ctx.pass_context,
            legalize_x86_vectors,
            function,
            layout,
            policy,
            parallel_loads=ctx.parallel_loads,
        )
        run_pass(ctx.pass_context, cse_constants, function)
        run_pass(ctx.pass_context, lower_x86_switches, function, layout, policy)
        run_pass(ctx.pass_context, lower_x86_mir, function, layout, policy)
        run_pass(
            ctx.pass_context,
            rewrite_generic_mir,
            function,
            layout,
            merge_store_bytes=8,
            combine_access_bytes=8,
            free_narrow_bits=32,
            cheap_factors=(3, 5, 9),
            fold_constant_selects=True,
            extend_loads=True,
        )
        run_pass(ctx.pass_context, lower_x86_selects, function, policy)
        run_pass(ctx.pass_context, split_x86_conditions, function)
        run_pass(ctx.pass_context, plan_x86_abi, function, llvm_function)
        run_pass(
            ctx.pass_context,
            legalize_scalar_types,
            function,
            X86_SCALAR_LEGALIZATION,
            layout,
        )
        run_pass(ctx.pass_context, materialize_x86_abi, function)
        run_pass(
            ctx.pass_context,
            legalize_scalar_operations,
            function,
            X86_SCALAR_LEGALIZATION,
        )
        function = run_pass_transform(
            run_ctx, x86_select_instructions, function, policy
        )
        # Selection decided what depends on the code it selected.
        policy = function_policy(function)
        run_pass(run_ctx, x86_combine, function)
        run_pass(run_ctx, x86_split_critical_edges, function)
        run_pass(
            run_ctx,
            x86_duplicate_return_blocks,
            function,
            policy.early_tail_duplication,
            policy.early_tail_duplication_frame_frequency,
        )
        run_pass(run_ctx, x86_place_operations, function, ctx.demand_placement)
        run_pass(run_ctx, x86_convert_cmovs, function, policy.cmov_conversion)
        run_pass(
            run_ctx,
            x86_schedule,
            function,
            ctx.scheduler,
            policy,
            ctx.count_clobbers,
        )
        run_pass(run_ctx, widen_setcc, function)
        run_pass(
            run_ctx,
            x86_allocate_registers,
            function,
            policy,
            ctx.regalloc,
            ctx.carry_loop_invariants,
        )
        run_pass(run_ctx, x86_reconstruct_stack_contents, function)
        run_pass(run_ctx, hoist_edge_moves, function)
        run_pass(run_ctx, x86_late_combine, function, policy)
        run_pass(
            run_ctx,
            x86_layout_frame,
            function,
            policy,
            stack_coloring=ctx.stack_coloring,
        )
        run_pass(run_ctx, x86_prologue_epilogue, function, policy)
        run_pass(
            run_ctx, x86_duplicate_return_blocks, function, policy.tail_duplication
        )
        run_pass(run_ctx, x86_insert_vzeroupper, function)
        run_pass(run_ctx, layout_blocks, function, policy.loop_alignment)
        run_pass(run_ctx, x86_break_false_dependencies, function)
    except PassPipelineStopped as stopped:
        ctx.asm_out.write(str(stopped.value))
        return

    # MIR-owned pool entries are named and emitted with their function.
    constant_pool = [
        constant
        for constant in function.constant_pool
        if isinstance(constant, LLVMGlobalVariable)
    ]
    ctx.symbol_names.update(x86_symbol_names(constant_pool, ctx.object_format))

    x86_emit_function(
        ctx.asm_out,
        llvm_function.name,
        function,
        function_number=function_number,
        linkage=llvm_function.linkage,
        symbol_names=ctx.symbol_names,
        alignment=policy.function_alignment,
        object_format=ctx.object_format,
        visibility=llvm_function.visibility,
        avx=X86Feature.FeatureAVX in policy.features,
        footer=footer,
    )
    if constant_pool:
        x86_emit_globals(
            ctx.asm_out,
            constant_pool,
            ctx.symbol_names,
            object_format=ctx.object_format,
            data_layout=DataLayout(
                llvm_function.parent.data_layout or DEFAULT_DATA_LAYOUT
            ),
            footer=False,
        )


def _pass_specifier(value: str) -> str | int:
    """Interpret decimal digits as a global pass index, otherwise a name."""
    return int(value) if value.isdecimal() else value


def _main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("llvm_ir", nargs=1)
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
        "--stack-coloring",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="share frame space between noninterfering spill slots (default: on)",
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
        "--no-cmov-conversion",
        dest="cmov_conversion",
        action="store_false",
        help="keep every cmov instead of branching in hot loops",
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
    args = parser.parse_args()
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

    llvm_ir = args.llvm_ir[0]
    with open(llvm_ir, encoding="utf-8") as fp:
        llvm_module = parse(fp)
        if llvm_module is None:
            sys.exit(1)

    selected_functions = set(args.function) if args.function is not None else None
    if selected_functions is not None:
        definitions = {f.name for f in llvm_module.functions if f}
        missing = selected_functions - definitions
        if missing:
            parser.error(
                "function definitions not found: " + ", ".join(sorted(missing))
            )

    if args.output == "-":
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
            demand_placement=args.demand_placement,
            regalloc=args.regalloc,
            carry_loop_invariants=args.carry_loop_invariants,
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
        module_globals = list(llvm_module.globals)
        function_number = 0
        for llvm_function in llvm_module.functions:
            if not llvm_function:
                continue
            if selected_functions is None or llvm_function.name in selected_functions:
                cg_function(cg_context, llvm_function, function_number, footer=False)
            function_number += 1
        if args.stop_after is None and args.stop_before is None:
            x86_emit_globals(
                asm_out,
                module_globals,
                symbol_names,
                object_format=object_format,
                data_layout=DataLayout(llvm_module.data_layout or DEFAULT_DATA_LAYOUT),
            )


if __name__ == "__main__":
    _main()
