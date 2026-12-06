#!/usr/bin/env python3
"""Clang's external code generator for optimized textual LLVM modules."""

from __future__ import annotations

import argparse
from typing import NoReturn

from cg_test import main as codegen


class BackendArgumentParser(argparse.ArgumentParser):
    def error(self, message: str) -> NoReturn:
        self.exit(1, f"{self.prog}: error: {message}\n")


def main() -> None:
    parser = BackendArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("-mcmodel", choices=("small",), default="small")
    parser.add_argument(
        "-mrelocation-model",
        choices=("static", "pic"),
        help="relocation model; TLS policy also reads the IR's PIC and PIE flags",
    )
    parser.add_argument("-mtls-dialect", choices=("gnu", "gnu2"), default="gnu")
    tls = parser.add_mutually_exclusive_group()
    tls.add_argument("-femulated-tls", action="store_true", help="unsupported")
    tls.add_argument("-fno-emulated-tls", dest="femulated_tls", action="store_false")
    parser.add_argument("-S", action="store_true", help="emit assembly for a -S build")
    parser.add_argument("llvm_ir")
    parser.add_argument("-o", required=True, help="path for the generated assembly")
    args = parser.parse_args()
    if args.femulated_tls:
        parser.error("-femulated-tls is unsupported")

    options = ["--enable-tlsdesc"] if args.mtls_dialect == "gnu2" else []
    if args.mrelocation_model is not None:
        options.append(f"--relocation-model={args.mrelocation_model}")
    try:
        codegen([*options, f"--output={args.o}", "--", args.llvm_ir])
    except (OSError, UnicodeError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")


if __name__ == "__main__":
    main()
