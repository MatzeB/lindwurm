from __future__ import annotations

from sys import stderr
from typing import TextIO

from .identifiers import IDENTIFIERS
from .tokens import (
    IntegerLiteral,
    INumber,
    Label,
    LabelID,
    StringLiteral,
    Symbol,
    Token,
    ValueID,
    ValueName,
    bar,
    colon,
    comma,
    dotdotdot,
    eos,
    equal,
    error,
    greater,
    lbracket,
    lcurly,
    less,
    lparen,
    rbracket,
    rcurly,
    rparen,
    star,
)

SPACES = " \t\n\r\x00"

SINGLE_CHAR_TOKENS = {
    "(": lparen,
    ")": rparen,
    "*": star,
    ",": comma,
    ":": colon,
    "<": less,
    "=": equal,
    ">": greater,
    "[": lbracket,
    "]": rbracket,
    "{": lcurly,
    "|": bar,
    "}": rcurly,
}


class Scanner:
    _istream: TextIO
    _c: str
    _error: bool

    def __init__(self, istream: TextIO) -> None:
        self._istream = istream
        self._c = ""
        self._error = False

    def _next(self) -> None:
        self._c = self._istream.read(1)

    def begin(self) -> None:
        assert self._c == ""
        self._next()

    def _scan_integer_literal(self) -> Token:
        number_str = self._c
        self._next()
        while (c := self._c).isdigit():
            number_str += c
            self._next()
        number = int(number_str)
        if self._c == ":":
            self._next()
            return LabelID(number)
        return IntegerLiteral(number)

    def _scan_varname(self) -> str:
        c = self._c
        chars = c
        assert c.isalpha() or c in "._$-"
        self._next()

        while (c := self._c).isalpha() or c.isdigit() or c in "._$-":
            chars += c
            self._next()
        return chars

    def _scan_symbol(self) -> Symbol | None:
        assert self._c == "@"
        self._next()
        c = self._c

        if c == '"':
            raise Exception("TODO")
        if c.isalpha() or c in "._$-":
            return Symbol(self._scan_varname())
        stderr.write(f"Error: No symbol or string after @, got {c}\n")
        self._error = True
        return None

    def _scan_value_name(self) -> ValueName | ValueID | None:
        assert self._c == "%"
        self._next()
        c = self._c
        if c.isdigit():
            number = c
            self._next()
            while (c := self._c).isdigit():
                number += c
                self._next()
            return ValueID(int(number))

        if not c.isalpha() or c in "._$-":
            stderr.write("Error: No symbol after %\n")
            self._error = True
            return None
        return ValueName(self._scan_varname())

    def _scan_quote(self) -> Token | None:
        assert self._c == '"'
        value = bytearray()
        while True:
            self._next()
            c = self._c
            if c == "":
                stderr.write("Error: string constant has no end\n")
                self._error = True
                break
            if c == "\\":
                self._next()
                c = self._c
                if c == "\\":
                    value += b"\\"
                else:
                    c0 = c
                    self._next()
                    c1 = self._c
                    value.append(int(c0 + c1, 16))
                continue
            if c == '"':
                self._next()
                break
            value += c.encode()
        return StringLiteral(bytes(value))

    def _scan_identifier(self) -> Token:
        chars = self._c
        self._next()

        while (c := self._c) != "" and (c.isalpha() or c.isdigit() or c == "_"):
            chars += c
            self._next()

        if c == ":":
            self._next()
            return Label(chars)

        identifier = IDENTIFIERS.get(chars)
        if identifier is not None:
            return identifier

        if chars[0] == "i":
            rest = chars[1:]
            if rest.isnumeric():
                return INumber(int(rest))

        stderr.write(f"Error: Unknown identifier '{chars}'\n")
        self._error = True
        return error

    def _skip_line_comment(self) -> None:
        self._next()
        while self._c != "" and self._c != "\n":
            self._next()

    def scan(self) -> Token:
        while True:
            c = self._c
            result: Token | None = None
            if c == "":
                return eos
            if c in SPACES:
                self._next()
                continue
            if c == "@":
                result = self._scan_symbol()
            elif c == "%":
                result = self._scan_value_name()
            elif c == ";":
                self._skip_line_comment()
                continue
            elif c == '"':
                result = self._scan_quote()
            elif c.isalpha() or c == "_":
                result = self._scan_identifier()
            elif c.isdigit() or c == "-":
                result = self._scan_integer_literal()
            elif (token := SINGLE_CHAR_TOKENS.get(c)) is not None:
                self._next()
                return token
            elif c == ".":
                self._next()
                if (c := self._c) != ".":
                    stderr.write("Expected ...\n")
                    self._error = True
                    self._next()
                    continue
                self._next()
                if (c := self._c) != ".":
                    stderr.write("Expected ...\n")
                    self._error = True
                    self._next()
                    continue
                self._next()
                return dotdotdot
            else:
                stderr.write(f"Unexpected char '{c}'\n")
                self._error = True
                self._next()
                continue

            if result is not None:
                return result
