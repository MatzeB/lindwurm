#!/usr/bin/env python3
from __future__ import annotations

import sys
from typing import cast

from ir.types import FunctionType
from isel.graph_builder import Builder
from llparse.parser import parse
from x86.cconv import decide_calling_conv


def _main() -> None:
    inp = sys.stdin
    functions = parse(inp)

    for function in functions:
        function_type = cast(FunctionType, function.type)
        calling_convention = decide_calling_conv(function_type)
        b = Builder(function, calling_convention)
        graph = b.build()
        print(graph)


if __name__ == "__main__":
    _main()
