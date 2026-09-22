#!/usr/bin/env python3
from __future__ import annotations

import argparse
import importlib
import sys
from dataclasses import dataclass
from sys import stderr
from typing import TextIO

import x86.isel as x86_isel
from analysis.block_frequency import (
    compute_block_frequencies,
    compute_branch_probabilities,
)
from analysis.function_cost import (
    FunctionCost,
    estimate_function_cost,
    print_cost_comparison,
)
from graph.loops import compute_loopinfo
from ir.ir import predecessor_blocks, successor_blocks
from ir.verify import context_str, print_verify_errors
from ir_opt.placement import place_operations
from llvm_ir.function import Function as IRFunction
from llvm_parse.parser import parse
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from scheduler.schedule import schedule_function
from x86.combine import x86_combine
from x86.cost import X86CostModel
from x86.cse import X86CSE
from x86.emit import x86_emit_function, x86_emit_globals, x86_symbol_names
from x86.flags import recompute_flags, x86_prepare_flag_rematerialization
from x86.frame import x86_layout_frame
from x86.isel import x86_select_instructions
from x86.mutate import make_jump
from x86.print import print_context
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers

PASS_NAMES = {
    "isel": "instruction selection",
    "combine": "combine",
    "placement": "code placement",
    "schedule": "scheduling",
    "critical-edges": "critical edge splitting",
    "regalloc": "register allocation",
    "frame": "frame layout",
}


@dataclass(slots=True)
class CGContext:
    asm_out: TextIO
    debug_out: TextIO | None
    symbol_names: dict[str, str]
    regalloc_cost_out: TextIO | None = None
    emit_cost_out: TextIO | None = None
    # Optional numeric snapshots for tools that compare costs without parsing
    # the human-readable report. Each entry is (before, after) allocation.
    regalloc_costs: dict[str, tuple[FunctionCost, FunctionCost]] | None = None
    # Print verified MIR to asm_out and end the pipeline at this pass.
    stop_after: str | None = None


def after_pass(ctx: CGContext, pass_id: str, function: MIFunction) -> bool:
    """Verify a pass result and return whether the requested endpoint was reached."""
    pass_name = PASS_NAMES[pass_id]
    debug_out = ctx.debug_out
    if debug_out is not None:
        debug_out.write(f"# After {pass_name}:\n")
        print_ctx = print_context(debug_out)
        print_function(print_ctx, function)

    verify_ctx = MIVerifyContext()
    with context_str(verify_ctx, f"after {pass_name}"):
        check_function(verify_ctx, function)

    if print_verify_errors(verify_ctx, "Function check failed:"):
        sys.exit(1)

    if ctx.stop_after == pass_id:
        print_function(print_context(ctx.asm_out), function)
        return True
    return False


def cg_function(
    ctx: CGContext, llvm_function: IRFunction, function_number: int
) -> None:
    function = x86_select_instructions(llvm_function)

    if after_pass(ctx, "isel", function):
        return

    x86_combine(function)

    if after_pass(ctx, "combine", function):
        return

    place_operations(function, UNSPILLABLE_REGISTERS, X86CSE())

    if after_pass(ctx, "placement", function):
        return

    schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        recompute_flags,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
    )

    if after_pass(ctx, "schedule", function):
        return

    for block in split_critical_edges(function):
        make_jump(block)

    if after_pass(ctx, "critical-edges", function):
        return

    before_cost = None
    frequencies = None
    cost_model = X86CostModel()
    if ctx.regalloc_cost_out is not None or ctx.regalloc_costs is not None:
        loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
        probabilities = compute_branch_probabilities(loops, successor_blocks)
        frequencies = compute_block_frequencies(loops, probabilities)
        before_cost = estimate_function_cost(function, frequencies, cost_model)

    x86_allocate_registers(function)

    stop = after_pass(ctx, "regalloc", function)

    if ctx.regalloc_cost_out is not None or ctx.regalloc_costs is not None:
        assert frequencies is not None and before_cost is not None
        after_cost = estimate_function_cost(function, frequencies, cost_model)
        if ctx.regalloc_costs is not None:
            ctx.regalloc_costs[llvm_function.name] = (before_cost, after_cost)
        if ctx.regalloc_cost_out is not None:
            print_cost_comparison(
                llvm_function.name, before_cost, after_cost, ctx.regalloc_cost_out
            )

    if stop:
        return

    x86_layout_frame(function)

    if after_pass(ctx, "frame", function):
        return

    emitted_cost = x86_emit_function(
        ctx.asm_out,
        llvm_function.name,
        function,
        function_number=function_number,
        linkage=llvm_function.linkage,
        symbol_names=ctx.symbol_names,
        cost_model=cost_model if ctx.emit_cost_out is not None else None,
    )
    if ctx.emit_cost_out is not None:
        assert emitted_cost is not None
        out = ctx.emit_cost_out
        out.write(
            f"Emitted function cost for {llvm_function.name} (heuristic units):\n"
        )
        out.write(f"  static: {emitted_cost.static:.3f}\n")
        out.write(f"  weighted per entry: {emitted_cost.weighted:.3f}\n")
        if emitted_cost.capped_blocks:
            out.write(
                f"  frequency cap applied to {emitted_cost.capped_blocks} blocks\n"
            )


def _main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("llvm_ir", nargs=1)
    parser.add_argument("-v", "--verbose", default=False, action="store_true")
    parser.add_argument("-d", "--debug", metavar="MODULE", default=[], action="append")
    parser.add_argument("-o", "--output", default="-")
    parser.add_argument(
        "--stop-after",
        choices=PASS_NAMES,
        help="end after this pass and write verified MIR instead of assembly",
    )
    parser.add_argument(
        "--regalloc-cost",
        action="store_true",
        help="report estimated instruction costs before/after regalloc to stderr",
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
        help="report emitted instruction costs, including stack adjustments, to stderr",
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

    if args.output == "-":
        asm_out = sys.stdout
    else:
        asm_out = open(args.output, "w", encoding="utf-8")  # noqa: SIM115

    debug_out = sys.stderr if args.verbose else None
    with asm_out:
        symbol_names = x86_symbol_names(llvm_module.globals)
        cg_context = CGContext(
            asm_out,
            debug_out,
            symbol_names,
            regalloc_cost_out=sys.stderr if args.regalloc_cost else None,
            emit_cost_out=sys.stderr if args.emit_cost else None,
            stop_after=args.stop_after,
        )
        function_number = 0
        for llvm_function in llvm_module.functions:
            if not llvm_function:
                continue
            cg_function(cg_context, llvm_function, function_number)
            function_number += 1
        if args.stop_after is None:
            x86_emit_globals(asm_out, llvm_module.globals, symbol_names)


if __name__ == "__main__":
    _main()
