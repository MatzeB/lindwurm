#!/usr/bin/env python3
from __future__ import annotations

import sys
from typing import TextIO

from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module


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

    out = print_context(sys.stdout, module)
    print_module(out, module)


if __name__ == "__main__":
    main()
