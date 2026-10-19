"""Read standalone LLVM types and constant payloads embedded in other IRs.

Global references and named types resolve against a module only when the
fragments share the parser that read it (`module_fragments()`); otherwise
they remain symbolic. Unlike module parsing, fragment parsing rejects
trailing tokens and raises.
"""

from __future__ import annotations

from io import StringIO

from llvm_ir.attributes import Attribute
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
        if parser.detached_block_labels:
            parser.resolve_detached_block_labels()
        if parser._errors or parser._scanner.had_error() or parser._t is not eos:
            raise ValueError("invalid LLVM fragment or trailing tokens")

    def type(self, text: str) -> Type:
        result = self._begin(text)._parse_type()
        self._finish()
        return result

    def attributes(self, text: str) -> tuple[Attribute, ...]:
        """The attributes of a function header, without group references."""
        result = self._begin(text)._parse_attributes(None, in_function_header=True)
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


def module_fragments(
    text: str, *, detached_block_labels: bool = False
) -> tuple[Module, Fragments]:
    """The module `text` holds, and fragments that resolve against it.
    With `detached_block_labels`, a `blockaddress` in a function that is
    only declared names a `BlockLabel`, as MIR's data does. Raises
    ValueError with the parser's messages."""
    scanner = Scanner(StringIO(text))
    scanner.begin()
    parser = Parser(scanner)
    parser.detached_block_labels = detached_block_labels
    parser.begin()
    module = parser.parse()
    if module is None:
        raise ValueError("; ".join(str(error) for error in parser._errors))
    return module, Fragments(parser)


def continue_module(fragments: Fragments, text: str) -> None:
    """Read more of the module that `fragments` resolve against. Raises
    ValueError with the parser's messages."""
    parser = fragments.parser
    # What fragments referred to without the module defining it stays a
    # stand-in, rather than an error of this part.
    unresolved = dict(parser._unresolved_globals)
    parser._unresolved_globals.clear()
    scanner = Scanner(StringIO(text))
    scanner.begin()
    parser._scanner = scanner
    parser._errors.clear()
    parser.begin()
    module = parser.parse()
    for key, placeholder in unresolved.items():
        parser._unresolved_globals.setdefault(key, placeholder)
    if module is None:
        raise ValueError("; ".join(str(error) for error in parser._errors))
