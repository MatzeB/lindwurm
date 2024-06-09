#!/usr/bin/env python3
from __future__ import annotations

import sys
from typing import TextIO

from llparse.parser import parse


def main() -> None:
    argv = sys.argv
    if len(argv) == 2:
        inp: TextIO = open(argv[1], encoding="utf-8")  # noqa: SIM115
    else:
        inp = sys.stdin

    functions = parse(inp)
    print(functions)


if __name__ == "__main__":
    main()
