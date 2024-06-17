#!/usr/bin/env python3
from __future__ import annotations

import sys
from pprint import pprint
from typing import TextIO

from llparse.parser import parse
from llprint.print import print_function, PrintContext


def main() -> None:
    argv = sys.argv
    if len(argv) == 2:
        inp: TextIO = open(argv[1], encoding="utf-8")  # noqa: SIM115
    else:
        inp = sys.stdin

    functions = parse(inp)
    #pprint(functions, compact=False, underscore_numbers=True, depth=7)

    out = PrintContext(sys.stdout)
    for function in functions:
        print_function(out, function)


if __name__ == "__main__":
    main()
