#!/usr/bin/env python3
import sys
import io
from sys import stderr
from tokens import (
    eos,
    error,
    lcurly,
    rcurly,
    IntType,
    IntegerLiteral,
    Symbol,
    lparen,
    rparen,
    lbracket,
    rbracket,
    Token,
)
from identifiers import IDENTIFIERS
from instruction_names import INSTRUCTIONS

SPACES = " \t\n\r\x00"

SINGLE_CHAR_TOKENS = {
    "{": lcurly,
    "}": rcurly,
    "(": lparen,
    ")": rparen,
    "[": lbracket,
    "]": rbracket,
}


class Scanner(object):
    def __init__(self, istream: io.TextIOBase):
        self._istream = istream
        self._c = None
        self._error = False

    def _next(self):
        self._c = self._istream.read(1)

    def begin(self):
        assert self._c is None
        self._next()

    def _scan_integer_literal(self):
        number = self._c
        self._next()
        while (c := self._c).isdigit():
            number += c
            self._next()
        return IntegerLiteral(int(number))

    def _scan_varname(self):
        c = self._c
        chars = c
        assert c.isalpha() or c in "._$-"
        self._next()

        while (c := self._c).isalpha() or c in "._$-":
            chars += c
            self._next()

        return Symbol(chars)

    def _scan_symbol(self):
        assert self._c == "@"
        self._next()
        c = self._c

        if c == '"':
            raise Exception("TODO")
        elif c.isalpha() or c in "._$-":
            return self._scan_varname()
        else:
            stderr.write(f"Error: No symbol or string after @\n")
            self._error = True
            return error

    def _scan_identifier(self):
        chars = self._c
        self._next()

        while (c := self._c) != "" and (c.isalpha() or c.isdigit() or c == "_"):
            chars += c
            self._next()

        identifier = IDENTIFIERS.get(chars)
        if identifier is not None:
            return identifier
        identifier = INSTRUCTIONS.get(chars)
        if identifier is not None:
            return identifier

        if chars[0] == "i":
            rest = chars[1:]
            if rest.isnumeric():
                return IntType(int(rest))

        stderr.write(f"Error: Unknown identifier '{chars}'\n")
        self._error = True
        return error

    def _scan_op(self):
        op = self._c
        self._next()
        if op == "." and self._c != "" and xid_start(self._c):
            i = self._scan_identifier()
            return lookup(i.value)

        while self._c != "" and self._c in self.operator_chars:
            op += self._c
            self._next()
        return id(op)

    def _scan_string_literal(self):
        c = self._c
        end_char = c
        string = c
        self._next()
        while self._c != "" and self._c != end_char:
            string += self._c
            self._next()
        if self._c == end_char:
            self._next()
        else:
            stderr.write(
                f"End of file while looking for end of {end_char}-string",
            )
            self._error = True
        string += end_char
        return string_literal(string)

    def _scan_number(self):
        digits = self._c
        self._next()
        while self._c != "" and self._c in self.digits:
            digits += self._c
            self._next()
        return number(digits)

    def _skip_line_comment(self):
        self._next()
        while self._c != "" and self._c != "\n":
            self._next()

    def scan(self):
        while True:
            c = self._c
            if c == "":
                return eos
            elif c in SPACES:
                self._next()
                continue
            elif c == "@":
                return self._scan_symbol()
            elif c == ";":
                return self._skip_line_comment()
            elif c.isalpha() or c == "_":
                return self._scan_identifier()
            elif c.isdigit():
                return self._scan_integer_literal()
            elif (token := SINGLE_CHAR_TOKENS.get(c)) is not None:
                self._next()
                return token
            else:
                stderr.write(f"Unexpected char '{c}'\n")
                self._error = True
                self._next()


if __name__ == "__main__":
    scanner = Scanner(sys.stdin)
    scanner.begin()
    while True:
        t = scanner.scan()
        print(f"{t}")
        if t is eos:
            break
