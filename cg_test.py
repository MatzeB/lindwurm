#!/usr/bin/env python3
from __future__ import annotations

import sys

from ir_print.printer import PrintContext, print_function
from llvm_parse.parser import parse
from x86.emit import x86_emit_function
from x86.isel import x86_select_instructions
from x86.regalloc import x86_allocate_registers


def _main() -> None:
    assert len(sys.argv) > 1
    with open(sys.argv[1], encoding="utf-8") as fp:
        ir_functions = parse(fp)

    out = PrintContext(sys.stdout)
    asm_out = sys.stdout
    for ir_function in ir_functions:
        function = x86_select_instructions(ir_function)
        print_function(out, function)

        x86_allocate_registers(function)
        x86_emit_function(asm_out, ir_function.name, function)


if __name__ == "__main__":
    _main()
