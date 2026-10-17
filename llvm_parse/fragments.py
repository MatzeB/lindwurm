"""Read standalone LLVM types and constant payloads embedded in other IRs.

Global references and named types resolve against a module only when the
fragments share the parser that read it (`module_fragments()`); otherwise
they remain symbolic. Unlike module parsing, fragment parsing rejects
trailing tokens and raises.
"""

from __future__ import annotations

from io import StringIO

from llvm_ir.module import Module
from llvm_ir.types import Type
from llvm_ir.values import Value
from llvm_parse.parser import Parser, id_asm
from llvm_parse.scanner import Scanner
from llvm_parse.tokens import eos


class Fragments:
    """Share symbolic globals and identified types within one MIR function,
    or with the module whose parser they continue."""

    def __init__(self, parser: Parser | None = None) -> None:
        self.parser = parser if parser is not None else Parser(Scanner(StringIO("")))

    def _begin(self, text: str) -> Parser:
        scanner = Scanner(StringIO(text))
        scanner.begin()
        self.parser._scanner = scanner
        self.parser._errors.clear()
        self.parser.begin()
        return self.parser

    def _finish(self) -> None:
        parser = self.parser
        if parser._errors or parser._scanner.had_error() or parser._t is not eos:
            raise ValueError("invalid LLVM fragment or trailing tokens")

    def definitions(self, text: str) -> None:
        """Seed named types from a standalone capture's type declarations."""
        parser = self._begin(text)
        if parser.parse() is None:
            raise ValueError("invalid LLVM type definitions")
        self._finish()

    def type(self, text: str) -> Type:
        result = self._begin(text)._parse_type()
        self._finish()
        return result

    def constant(self, text: str) -> Value:
        parser = self._begin(text)
        typ = parser._parse_type()
        result = (
            parser._parse_inline_asm()
            if parser._t is id_asm
            else parser._parse_constant(typ)
        )
        self._finish()
        return result


def module_fragments(text: str) -> tuple[Module, Fragments]:
    """The module `text` holds, and fragments that resolve against it.
    Raises ValueError with the parser's messages."""
    scanner = Scanner(StringIO(text))
    scanner.begin()
    parser = Parser(scanner)
    parser.begin()
    module = parser.parse()
    if module is None:
        raise ValueError("; ".join(str(error) for error in parser._errors))
    return module, Fragments(parser)
