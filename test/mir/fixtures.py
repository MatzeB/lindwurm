"""Explicit module setup for unit tests of MIR fragments and LLVM transfer.

Production parse_mir accepts complete files only. Fragment tests prepend the
same concrete x86 target declarations as the handwritten .mi test inputs.
"""

from __future__ import annotations

from io import StringIO
from typing import Any, TextIO

from isel.generic_parse import _parse_value
from isel.llvm2mir import llvm2mir
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from mir_parse.parse import Parser
from mir_parse.scan import EOS, Scanner
from mir_print.print import print_target
from x86.parse import parse_context, parse_mir
from x86.print import print_context
from x86.target_info import effective_target


def parse_generic_attribute(text: str) -> object:
    """Decode one attribute value with the aliases the fragment tests import.

    Lexical tests do not need to add arbitrary fields to a real opcode.
    """
    scanner = Scanner(StringIO(text))
    scanner.begin()
    parser = Parser(scanner, parse_context())
    parser.dialect_imports = {"g": "generic", "x": "x86"}
    parser.advance()
    value = _parse_value(parser)
    parser.expect(EOS)
    return value


def parse_mir_fragment(stream: TextIO) -> list[MIFunction]:
    text = stream.read()
    first = next(
        (
            line.strip()
            for line in text.splitlines()
            if line.strip() and not line.lstrip().startswith("//")
        ),
        "",
    )
    if not first.startswith("target "):
        out = StringIO()
        print_target(print_context(out), effective_target())
        text = out.getvalue() + text
    if " = import " not in text:
        lines = text.splitlines(keepends=True)
        function_index = next(
            index
            for index, line in enumerate(lines)
            if line.lstrip().startswith("func ")
        )
        lines[function_index:function_index] = [
            "g = import generic\n",
            "x = import x86\n",
        ]
        text = "".join(lines)
    return parse_mir(StringIO(text)).functions


def transfer_to_mir(
    source: Function,
    *,
    module: MIModule | None = None,
    layout: DataLayout | None = None,
    **options: Any,
) -> MIFunction:
    """Transfer a test function into an explicit module with its LLVM layout.

    Empty LLVM layouts use the equivalent minimal ``e`` specification required
    by MIR target declarations. Tests of another layout provide it explicitly.
    """
    if module is None:
        layout = source.parent.data_layout if layout is None else layout
        target = effective_target(
            source.parent.target_triple, layout.specification_bytes or b"e"
        )
        module = MIModule(target)
    function = llvm2mir(source, module=module, **options)
    # Like --run-pass on a standalone capture, tests use this as input to
    # isolated passes without running their pipeline predecessors.
    function.generic_phase = None
    return function
