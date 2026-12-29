#!/usr/bin/env python3
"""Clang's external code generator for optimized textual LLVM modules."""

from __future__ import annotations

import argparse
from typing import NoReturn

from asm_emit.elf_sections import SectionOptions, add_section_arguments
from cg_test import main as codegen
from llvm_ir.keywords import InvalidKeywordError
from x86.codegen_options import (
    add_codegen_arguments,
    codegen_argument_error,
    codegen_arguments,
)
from x86.inline_asm import InlineAsmRefusedError
from x86.policy import UnsupportedAttributeError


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
    parser.add_argument(
        "-split-dwarf-file",
        metavar="NAME",
        help="split DWARF: the .dwo file's name as the skeleton records it",
    )
    parser.add_argument(
        "-split-dwarf-output",
        metavar="PATH",
        help="accepted; the assembler writes the .dwo file, not this backend",
    )
    parser.add_argument("llvm_ir")
    parser.add_argument("-o", required=True, help="path for the generated assembly")
    add_section_arguments(parser)
    add_codegen_arguments(parser)
    args = parser.parse_args()
    if error := codegen_argument_error(args):
        parser.error(error)
    if args.femulated_tls:
        parser.error("-femulated-tls is unsupported")

    options = ["--enable-tlsdesc"] if args.mtls_dialect == "gnu2" else []
    if args.mrelocation_model is not None:
        options.append(f"--relocation-model={args.mrelocation_model}")
    if args.split_dwarf_file is not None:
        options.append(f"--split-dwarf-file={args.split_dwarf_file}")
    options.extend(
        SectionOptions(
            args.function_sections,
            args.data_sections,
            args.unique_section_names == "true",
        ).arguments()
    )
    options.extend(codegen_arguments(args, include_output=True))
    try:
        codegen([*options, f"--output={args.o}", "--", args.llvm_ir])
    except (
        OSError,
        UnicodeError,
        InvalidKeywordError,
        UnsupportedAttributeError,
        InlineAsmRefusedError,
    ) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")


if __name__ == "__main__":
    main()
