from __future__ import annotations

import re
import string
from collections.abc import Callable
from sys import stderr, stdin
from typing import TextIO

from .identifiers import IDENTIFIERS
from .tokens import (
    AttrGroupID,
    BNumber,
    ComdatName,
    DbgRecordName,
    FloatBitsLiteral,
    FloatLiteral,
    HexDoubleLiteral,
    Identifier,
    IntegerLiteral,
    INumber,
    Label,
    LabelID,
    MetadataName,
    StringLiteral,
    SummaryID,
    Symbol,
    SymbolID,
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
    exclaim,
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

# A set rather than a string: `"" in " \t"` is true, so at end of input a
# string would read as whitespace.
SPACES = frozenset(" \t\n\r\x00")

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

HEX_DIGITS = frozenset(string.hexdigits)
# `0x` followed by one of these letters gives the bits of a wider or narrower
# format than double; the number is how many bits that format has.
HEX_FLOAT_PREFIXES = {"K": 80, "L": 128, "M": 128, "H": 16, "R": 16}
HEX_WORD = re.compile(r"[usf]0x[0-9a-fA-F]+")
UINT64_MASK = (1 << 64) - 1


def _is_name_char(c: str) -> bool:
    """Whether `c` may be part of a label or an unquoted name."""
    return c != "" and (c.isalnum() or c in "._$-")


def _is_name_start(c: str) -> bool:
    return c != "" and (c.isalpha() or c in "._$-")


class Scanner:
    _istream: TextIO
    _c: str
    _error: bool
    _line: int
    # Characters read too far, to be scanned again. Never holds a newline.
    _pushed_back: str
    #: The line the token `scan()` returned last started on. The parser reads
    #: one token ahead, so its own position is no use for placing a message.
    token_line: int
    #: Every message reported on the input, the parser's too, in order.
    diagnostics: list[str]

    def __init__(self, istream: TextIO) -> None:
        self._istream = istream
        self.diagnostics = []
        self._c = ""
        self._error = False
        self._line = 1
        self._pushed_back = ""
        self.token_line = 1

    def _next(self) -> None:
        if self._c == "\n":
            self._line += 1
        pushed_back = self._pushed_back
        if pushed_back:
            self._c = pushed_back[0]
            self._pushed_back = pushed_back[1:]
        else:
            self._c = self._istream.read(1)

    def _push_back(self, chars: str) -> None:
        """Make `chars` the input again, in front of the current character."""
        if not chars:
            return
        assert "\n" not in chars
        self._pushed_back = chars[1:] + self._c + self._pushed_back
        self._c = chars[0]

    def begin(self) -> None:
        assert self._c == ""
        self._next()

    def had_error(self) -> bool:
        return self._error

    def _report(self, message: str) -> None:
        message = f"line {self._line}: {message}"
        stderr.write(f"{message}\n")
        self.diagnostics.append(message)
        self._error = True

    def _scan_while(self, accept: Callable[[str], bool]) -> str:
        chars = ""
        while (c := self._c) != "" and accept(c):
            chars += c
            self._next()
        return chars

    def _scan_exponent(self, markers: str) -> str:
        """`[eE][-+]?[0-9]+`, or nothing if that is not what follows."""
        c = self._c
        if c == "" or c not in markers:
            return ""
        chars = c
        self._next()
        if self._c != "" and self._c in "+-":
            chars += self._c
            self._next()
        digits = self._scan_while(str.isdigit)
        if not digits:
            self._push_back(chars)
            return ""
        return chars + digits

    def _scan_hex_literal(self, sign: str) -> Token:
        """After `0x`: the bits of a floating point value, or a C style
        hexadecimal floating point literal."""
        prefix = ""
        if sign == "" and self._c in HEX_FLOAT_PREFIXES:
            prefix = self._c
            self._next()
        digits = self._scan_while(HEX_DIGITS.__contains__)
        if not digits:
            self._report("Expected hexadecimal digits after 0x")
            return error

        if self._c == ".":
            self._next()
            fraction = self._scan_while(HEX_DIGITS.__contains__)
            exponent = self._scan_exponent("pP")
            if prefix or not exponent:
                self._report("Malformed hexadecimal floating-point literal")
                return error
            return FloatLiteral(f"{sign}0x{digits}.{fraction}{exponent}")
        if sign:
            self._report("Hexadecimal floating-point bits cannot have a sign")
            return error

        if not prefix:
            return HexDoubleLiteral(int(digits, 16) & UINT64_MASK)
        if prefix == "K":
            # The 16 bits of sign and exponent first, then the significand.
            bits = (int(digits[:4], 16) << 64) | int(digits[4:20] or "0", 16)
            too_long = len(digits) > 20
        elif prefix in "LM":
            # The low 64 bits first; fewer than sixteen digits are all of the
            # high half, as LLVM reads them.
            if len(digits) < 16:
                bits = int(digits, 16) << 64
            else:
                bits = int(digits[:16], 16) | (int(digits[16:32] or "0", 16) << 64)
            too_long = len(digits) > 32
        else:
            bits = int(digits, 16)
            too_long = bits >= 1 << 16
        if too_long:
            self._report(f"Hexadecimal constant too large for 0x{prefix}")
            return error
        return FloatBitsLiteral(f"0x{prefix}", bits, HEX_FLOAT_PREFIXES[prefix])

    def _scan_special_float(self, sign: str) -> Token:
        """After a sign that no digit follows: `inf`, `qnan`, `nan(0x...)`."""
        word = self._scan_while(_is_name_char)
        if word in ("inf", "qnan"):
            return FloatLiteral(sign + word)
        if word in ("nan", "snan") and self._c == "(":
            self._next()
            payload = self._scan_while(lambda c: c not in ")\n")
            if self._c != ")":
                self._report("Unclosed nan literal")
                return error
            self._next()
            if payload[:2] == "0x" and all(c in HEX_DIGITS for c in payload[2:]):
                return FloatLiteral(f"{sign}{word}({payload})")
        self._report(f"Expected number after '{sign}', got '{word}'")
        return error

    def _maybe_scan_label_tail(self, start: str) -> Label | None:
        """The label `start` begins, if the name characters that follow end in
        a colon; nothing is consumed otherwise."""
        rest = self._scan_while(_is_name_char)
        if self._c == ":":
            self._next()
            return Label(start + rest)
        self._push_back(rest)
        return None

    def _scan_number(self) -> Token:
        sign = ""
        if self._c in "+-":
            sign = self._c
            self._next()
            if not self._c.isdigit():
                if sign == "-" and (label := self._maybe_scan_label_tail(sign)):
                    return label
                return self._scan_special_float(sign)

        digits = self._scan_while(str.isdigit)
        if digits == "0" and self._c == "x":
            self._next()
            return self._scan_hex_literal(sign)
        # Letters behind the digits: `1st:` and `-3x:` are labels.
        if (
            sign != "+"
            and _is_name_char(self._c)
            and self._c != "."
            and (label := self._maybe_scan_label_tail(sign + digits))
        ):
            return label

        if self._c == ".":
            self._next()
            if self._c == ".":
                # `0...` cannot happen, but do not swallow a following `...`.
                self._push_back(".")
            else:
                fraction = self._scan_while(str.isdigit)
                exponent = self._scan_exponent("eE")
                return FloatLiteral(f"{sign}{digits}.{fraction}{exponent}")

        if sign == "+":
            self._report("Integer literal cannot have a plus sign")
            return error
        if self._c == ":":
            self._next()
            # `-3:` is a label called "-3", `3:` the block numbered 3.
            return Label(sign + digits) if sign else LabelID(int(digits))
        return IntegerLiteral(int(sign + digits))

    def _scan_quoted_name(self) -> str | None:
        token = self._scan_quote()
        if token is None:
            return None
        # A name is a byte string as far as LLVM is concerned.
        return token.value.decode("utf-8", errors="surrogateescape")

    def _scan_symbol(self) -> Token | None:
        assert self._c == "@"
        self._next()
        c = self._c

        if c == '"':
            name = self._scan_quoted_name()
            return Symbol(name) if name is not None else None
        if c.isdigit():
            return SymbolID(int(self._scan_while(str.isdigit)))
        if _is_name_start(c):
            return Symbol(self._scan_while(_is_name_char))
        self._report(f"No symbol or string after @, got '{c}'")
        return None

    def _scan_value_name(self) -> Token | None:
        assert self._c == "%"
        self._next()
        c = self._c
        if c == '"':
            name = self._scan_quoted_name()
            return ValueName(name) if name is not None else None
        if c.isdigit():
            return ValueID(int(self._scan_while(str.isdigit)))
        if _is_name_start(c):
            return ValueName(self._scan_while(_is_name_char))
        self._report("No symbol after %")
        return None

    def _scan_comdat_name(self) -> Token | None:
        assert self._c == "$"
        self._next()
        c = self._c
        if c == '"':
            name = self._scan_quoted_name()
            return ComdatName(name) if name is not None else None
        if _is_name_start(c):
            name = self._scan_while(_is_name_char)
            if self._c == ":":
                # `$` may start a label as well.
                self._next()
                return Label("$" + name)
            return ComdatName(name)
        self._report("No name after $")
        return None

    def _scan_attr_group_id(self) -> Token | None:
        assert self._c == "#"
        self._next()
        if self._c.isdigit():
            return AttrGroupID(int(self._scan_while(str.isdigit)))
        if _is_name_start(self._c):
            return DbgRecordName(self._scan_while(_is_name_char))
        self._report("No number or name after #")
        return None

    def _scan_summary_id(self) -> Token | None:
        assert self._c == "^"
        self._next()
        if self._c.isdigit():
            return SummaryID(int(self._scan_while(str.isdigit)))
        self._report("No number after ^")
        return None

    def _scan_exclaim(self) -> Token:
        assert self._c == "!"
        self._next()
        c = self._c
        if not (_is_name_start(c) or c == "\\"):
            return exclaim
        name = bytearray()
        while _is_name_char(c := self._c) or c == "\\":
            self._next()
            if c != "\\":
                name += c.encode()
                continue
            escape = self._c
            self._next()
            escape += self._c
            self._next()
            if len(escape) == 2 and all(h in HEX_DIGITS for h in escape):
                name.append(int(escape, 16))
            else:
                # No escape after all: the backslash stands for itself.
                name += b"\\"
                if "\n" in escape:
                    self._report("Metadata name ends in a backslash")
                else:
                    self._push_back(escape)
        return MetadataName(name.decode("utf-8", errors="surrogateescape"))

    def _scan_quote(self) -> StringLiteral | None:
        assert self._c == '"'
        # The string ends at the next quote whatever precedes it; only then do
        # the escapes mean anything.
        raw = ""
        while True:
            self._next()
            c = self._c
            if c == "":
                self._report("String constant has no end")
                break
            if c == '"':
                self._next()
                break
            raw += c

        value = bytearray()
        index = 0
        while index < len(raw):
            c = raw[index]
            index += 1
            if c != "\\":
                value += c.encode("utf-8", errors="surrogateescape")
            elif raw[index : index + 1] == "\\":
                value += b"\\"
                index += 1
            elif len(digits := raw[index : index + 2]) == 2 and all(
                digit in HEX_DIGITS for digit in digits
            ):
                value.append(int(digits, 16))
                index += 2
            else:
                # Not an escape, so the backslash stands for itself.
                value += b"\\"
        return StringLiteral(bytes(value))

    def _scan_identifier(self) -> Token:
        # A label may hold more than a keyword does, so whether this is one
        # only shows at its end.
        chars = self._scan_while(_is_name_char)
        if self._c == ":":
            self._next()
            return Label(chars)

        word_length = 0
        while word_length < len(chars) and (
            chars[word_length].isalnum() or chars[word_length] == "_"
        ):
            word_length += 1
        if word_length == 0:
            # Something like `.x` or `-x` that did not turn out to be a label.
            self._report(f"Unexpected char '{chars[0]}'")
            self._push_back(chars[1:])
            return error
        self._push_back(chars[word_length:])
        chars = chars[:word_length]

        identifier = IDENTIFIERS.get(chars)
        if identifier is not None:
            return identifier

        if chars[0] in "ib" and chars[1:].isdecimal():
            bits = int(chars[1:])
            return INumber(bits) if chars[0] == "i" else BNumber(bits)

        if HEX_WORD.fullmatch(chars) is not None:
            digits = chars[3:]
            value = int(digits, 16)
            if chars[0] == "f":
                return FloatBitsLiteral("f0x", value, 4 * len(digits))
            if chars[0] == "s" and value != 0:
                # Signed at the width of its highest set bit.
                value -= 1 << value.bit_length()
            return IntegerLiteral(value)

        return Identifier(chars)

    def _skip_line_comment(self) -> None:
        self._next()
        while self._c != "" and self._c != "\n":
            self._next()

    def _skip_block_comment(self) -> None:
        """`/* ... */`"""
        assert self._c == "/"
        self._next()
        if self._c != "*":
            self._report("Unexpected char '/'")
            return
        previous = ""
        while True:
            self._next()
            c = self._c
            if c == "":
                self._report("Comment has no end")
                return
            if previous == "*" and c == "/":
                self._next()
                return
            previous = c

    def scan(self) -> Token:
        while True:
            c = self._c
            if c in SPACES:
                self._next()
                continue
            if c == ";":
                self._skip_line_comment()
                continue
            if c == "/":
                self._skip_block_comment()
                continue

            # Past the whitespace, so this is where the token starts and the
            # line anything wrong with it should be reported against.
            self.token_line = self._line

            result: Token | None = None
            if c == "":
                return eos
            if c == "@":
                result = self._scan_symbol()
            elif c == "%":
                result = self._scan_value_name()
            elif c == "$":
                result = self._scan_comdat_name()
            elif c == "#":
                result = self._scan_attr_group_id()
            elif c == "^":
                result = self._scan_summary_id()
            elif c == "!":
                result = self._scan_exclaim()
            elif c == '"':
                result = self._scan_quote()
                if result is not None and self._c == ":":
                    # A quoted label.
                    self._next()
                    name = result.value.decode("utf-8", errors="surrogateescape")
                    result = Label(name)
            elif c.isalpha() or c == "_":
                result = self._scan_identifier()
            elif c.isdigit() or c in "+-":
                result = self._scan_number()
            elif (token := SINGLE_CHAR_TOKENS.get(c)) is not None:
                self._next()
                return token
            elif c == ".":
                # As LLVM's lexer: a label first, such as `.L.entry:` or the
                # `..loopexit_crit_edge.i:` of passes that prefix a dot to a
                # name beginning with one, then `...`.
                self._next()
                if (label := self._maybe_scan_label_tail(".")) is not None:
                    return label
                if self._c != ".":
                    self._push_back(".")
                    result = self._scan_identifier()
                else:
                    self._next()
                    if self._c != ".":
                        self._report("Expected ...")
                        continue
                    self._next()
                    return dotdotdot
            else:
                self._report(f"Unexpected char '{c}'")
                self._next()
                continue

            if result is not None:
                return result


def main() -> None:
    """Dump the token stream of the LLVM IR on stdin."""
    scanner = Scanner(stdin)
    scanner.begin()
    while True:
        token = scanner.scan()
        print(f"{token}")
        if token is eos:
            break


if __name__ == "__main__":
    main()
