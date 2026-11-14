from __future__ import annotations

import argparse
import sys
from contextlib import ExitStack

from mir.mimodule import MIModule
from mir_print.print import print_file
from x86.gen.registers import R_RAX
from x86.print import print_context
from x86.target_info import effective_target

from . import parse_assembly
from .cost import print_function_cost
from .operands import AssemblyError, register


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Import x86-64 AT&T assembly into SSA MIR"
    )
    parser.add_argument(
        "assembly", nargs="?", default="-", help="input file, or - for stdin"
    )
    returns = parser.add_mutually_exclusive_group()
    returns.add_argument(
        "--return-register", action="append", help="result register (default: rax)"
    )
    returns.add_argument(
        "--void", action="store_true", help="function has no return value"
    )
    costs = parser.add_mutually_exclusive_group()
    costs.add_argument(
        "--cost",
        action="store_true",
        help="report imported function costs to stderr alongside MIR on stdout",
    )
    costs.add_argument(
        "--cost-only",
        action="store_true",
        help="print only imported function costs to stdout",
    )
    args = parser.parse_args()
    try:
        registers = (
            ()
            if args.void
            else tuple(
                register("%" + name.removeprefix("%")) for name in args.return_register
            )
            if args.return_register
            else (R_RAX,)
        )
        with ExitStack() as stack:
            stream = (
                sys.stdin
                if args.assembly == "-"
                else stack.enter_context(open(args.assembly, encoding="utf-8"))
            )
            functions = parse_assembly(stream, return_registers=registers)
        if not args.cost_only:
            module = MIModule(effective_target())
            for function in functions:
                module.add(function)
            print_file(print_context(sys.stdout), module)
        for function in functions:
            if args.cost or args.cost_only:
                print_function_cost(
                    function, sys.stdout if args.cost_only else sys.stderr
                )
    except (AssemblyError, OSError) as error:
        parser.exit(1, f"asm2mir: {error}\n")


if __name__ == "__main__":
    main()
