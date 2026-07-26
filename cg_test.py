#!/usr/bin/env python3
from __future__ import annotations

import argparse
import importlib
import sys
from dataclasses import dataclass
from sys import stderr
from typing import TextIO

from ir_opt.cse import cse_region
from ir_print.printer import PrintContext, print_function
from ir_verify.verify import VerifyContext, check_function, context_str
from llvm_ir.function import Function as IRFunction
from llvm_parse.parser import parse
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from scheduler.schedule import schedule_function
from x86.combine import x86_combine
from x86.emit import x86_emit_function
from x86.isel import x86_select_instructions
from x86.mutate import make_jump
from x86.regalloc import x86_allocate_registers


@dataclass(slots=True)
class CGContext:
    asm_out: TextIO
    debug_out: TextIO | None


def after_pass(ctx: CGContext, pass_name: str, function: MIFunction) -> None:
    debug_out = ctx.debug_out
    if debug_out is not None:
        debug_out.write(f"# After {pass_name}:\n")
        print_ctx = PrintContext(debug_out)
        print_function(print_ctx, function)

    verify_ctx = VerifyContext()
    with context_str(verify_ctx, f"after {pass_name}"):
        check_function(verify_ctx, function)

    if errors := verify_ctx.errors:
        stderr.write("Function check failed:\n")
        for error in errors:
            stderr.write(f"  {error}\n")
        sys.exit(1)


def cg_function(ctx: CGContext, llvm_function: IRFunction) -> None:
    function = x86_select_instructions(llvm_function)

    after_pass(ctx, "instruction selection", function)

    cse_region(function)

    after_pass(ctx, "CSE", function)

    x86_combine(function)

    after_pass(ctx, "combine", function)

    schedule_function(function)

    after_pass(ctx, "scheduling", function)

    split_critical_edges(function, make_jump)

    after_pass(ctx, "critical edge splitting", function)

    x86_allocate_registers(function)

    after_pass(ctx, "register allocation", function)

    x86_emit_function(ctx.asm_out, llvm_function.name, function)


def _main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("llvm_ir", nargs=1)
    parser.add_argument("-v", "--verbose", default=False, action="store_true")
    parser.add_argument("-d", "--debug", metavar="MODULE", default=[], action="append")
    parser.add_argument("-o", "--output", default="-")
    args = parser.parse_args()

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
        cg_context = CGContext(asm_out, debug_out)
        for llvm_function in llvm_module.functions:
            if not llvm_function:
                continue
            cg_function(cg_context, llvm_function)


if __name__ == "__main__":
    _main()
