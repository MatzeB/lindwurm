#!/usr/bin/env python3
from __future__ import annotations

import sys
from sys import stderr
from typing import TextIO

from ir_check.check import CheckContext, chek_function
from ir_print.printer import PrintContext, print_function
from llvm_ir.function import Function as IRFunction
from llvm_parse.parser import parse
from scheduler.schedule import schedule_block
from x86.emit import x86_emit_function
from x86.isel import x86_select_instructions
from x86.regalloc import x86_allocate_registers


def cg_function(asm_out: TextIO, ir_function: IRFunction) -> None:
    function = x86_select_instructions(ir_function)

    print_ctx = PrintContext(sys.stdout)
    print_function(print_ctx, function)

    for block in function.blocks:
        schedule_block(block)
    print_function(print_ctx, function)

    x86_allocate_registers(function)

    check_ctx = CheckContext(registers_assigned=True)
    chek_function(check_ctx, function)
    if errors := check_ctx.errors:
        stderr.write("Function check failed:\n")
        for error in errors:
            stderr.write(f"  {error}\n")
        sys.exit(1)

    x86_emit_function(asm_out, ir_function.name, function)


def _main() -> None:
    assert len(sys.argv) > 1
    with open(sys.argv[1], encoding="utf-8") as fp:
        ir_functions = parse(fp)

    asm_out = sys.stdout
    for ir_function in ir_functions:
        cg_function(asm_out, ir_function)


if __name__ == "__main__":
    _main()
