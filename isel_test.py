#!/usr/bin/env python3
from __future__ import annotations

import sys

from isel.printer import PrintContext, print_function
from llparse.parser import parse
from regalloc.liveness import compute
from x86.isel import build_x86_function


def _main() -> None:
    assert len(sys.argv) > 1
    with open(sys.argv[1], encoding="utf-8") as fp:
        ir_functions = parse(fp)

    out = PrintContext(sys.stdout)
    for ir_function in ir_functions:
        function = build_x86_function(ir_function)
        print_function(out, function)

        compute(function)


if __name__ == "__main__":
    _main()
