#!/usr/bin/env python3
from __future__ import annotations

import argparse
import sys
from collections.abc import Callable
from typing import TextIO

from ir.verify import context_str, print_verify_errors
from ir_opt.placement import place_operations
from mir.critical_edges import split_critical_edges
from mir.mifunction import MIFunction
from mir.parse import ParseError
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from scheduler.schedule import schedule_function
from x86.combine import x86_combine
from x86.cse import X86CSE
from x86.flags import recompute_flags, x86_prepare_flag_rematerialization
from x86.frame import x86_layout_frame
from x86.mutate import make_jump
from x86.parse import parse_mir
from x86.print import print_context
from x86.regalloc import UNSPILLABLE_REGISTERS, x86_allocate_registers


def _split_critical_edges(function: MIFunction) -> None:
    for block in split_critical_edges(function):
        make_jump(block)


PASSES: dict[str, Callable[[MIFunction], None]] = {
    "combine": x86_combine,
    "placement": lambda function: place_operations(
        function, UNSPILLABLE_REGISTERS, X86CSE()
    ),
    "schedule": lambda function: schedule_function(
        function,
        UNSPILLABLE_REGISTERS,
        recompute_flags,
        prepare_rematerialization=x86_prepare_flag_rematerialization,
    ),
    "critical-edges": _split_critical_edges,
    "regalloc": x86_allocate_registers,
    "frame": x86_layout_frame,
}


def _check(function: MIFunction, what: str) -> None:
    verify_ctx = MIVerifyContext()
    with context_str(verify_ctx, what):
        check_function(verify_ctx, function)
    if print_verify_errors(verify_ctx, "Function check failed:"):
        sys.exit(1)


def run_passes(function: MIFunction, pass_names: list[str]) -> None:
    _check(function, "after parsing")
    for pass_name in pass_names:
        pass_function = PASSES.get(pass_name)
        if pass_function is None:
            known = ", ".join(PASSES)
            sys.stderr.write(f"Unknown pass '{pass_name}'; known passes: {known}\n")
            sys.exit(1)
        pass_function(function)
        _check(function, f"after {pass_name}")


def _main() -> None:
    parser = argparse.ArgumentParser(
        description="Read MIR, optionally run passes over it, print it back."
    )
    parser.add_argument("mir", nargs=1)
    parser.add_argument(
        "--run-pass",
        metavar="NAME[,NAME…]",
        default="",
        help=f"passes to run, in order: {', '.join(PASSES)}",
    )
    parser.add_argument("-o", "--output", default="-")
    args = parser.parse_args()

    pass_names = [name for name in args.run_pass.split(",") if name]

    try:
        with open(args.mir[0], encoding="utf-8") as fp:
            functions = parse_mir(fp)
    except ParseError as error:
        sys.stderr.write(f"{args.mir[0]}: {error}\n")
        sys.exit(1)

    out: TextIO = sys.stdout
    if args.output != "-":
        out = open(args.output, "w", encoding="utf-8")  # noqa: SIM115
    with out:
        for function in functions:
            run_passes(function, pass_names)
            print_function(print_context(out), function)


if __name__ == "__main__":
    _main()
