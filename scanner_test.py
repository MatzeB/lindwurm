#!/usr/bin/env python3
from __future__ import annotations

import sys

from llvm_parse.scanner import Scanner
from llvm_parse.tokens import eos


def main() -> None:
    scanner = Scanner(sys.stdin)
    scanner.begin()
    while True:
        t = scanner.scan()
        print(f"{t}")
        if t is eos:
            break


if __name__ == "__main__":
    main()
