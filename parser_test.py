#!/usr/bin/env python3
from __future__ import annotations

import sys
from typing import TextIO

from llvm_parse.parser import parse
from llvm_print.print import PrintContext, print_function


def main() -> None:
    argv = sys.argv
    if len(argv) == 2:
        inp: TextIO = open(argv[1], encoding="utf-8")  # noqa: SIM115
    else:
        inp = sys.stdin

    module = parse(inp)
    if module is None:
        sys.exit(1)

    # pprint(functions, compact=False, underscore_numbers=True, depth=7)

    out = PrintContext(sys.stdout)
    for function in module.functions:
        print_function(out, function)


if __name__ == "__main__":
    main()
