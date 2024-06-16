#!/usr/bin/env python3
from __future__ import annotations

import sys

from isel.printer import PrintContext, print_graph
from llparse.parser import parse
from x86.isel import build_x86_graph


def _main() -> None:
    inp = sys.stdin
    functions = parse(inp)

    out = PrintContext(sys.stdout)
    for function in functions:
        graph = build_x86_graph(function)
        print_graph(out, graph)


if __name__ == "__main__":
    _main()
