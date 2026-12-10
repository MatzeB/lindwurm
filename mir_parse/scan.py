from __future__ import annotations

from dataclasses import dataclass, field
from string import ascii_letters, digits, hexdigits
from typing import TextIO


@dataclass(slots=True, frozen=True)
class Token:
    """Punctuation and structural markers.

    The ones below are module-level singletons; compare them with `is`, the way
    the rest of the codebase compares `OperationName` and `Register`.
    """

    text: str

    def __repr__(self) -> str:
        return self.text


@dataclass(slots=True, frozen=True, repr=False)
class Name(Token):
    """An identifier: an opcode, a value name, a register, a keyword. A
    symbol that is not one, such as LLVM's `@"two words"`, is quoted
    (`quote_name()`), and scans as the name inside the quotes."""


@dataclass(slots=True, frozen=True, repr=False)
class QuotedName(Name):
    """A quoted identifier or string; never a bare keyword."""


@dataclass(slots=True, frozen=True, repr=False)
class QuotedBytes(Token):
    """A byte string, `b"..."`, the quoted string's text as the scanner
    reads it (`_scan_quoted()`): `encode_quoted_bytes()` gives the bytes."""


@dataclass(slots=True, frozen=True, repr=False)
class Number(Token):
    """An integer literal: decimal, hexadecimal, or explicitly signed."""

    value: int = 0


@dataclass(slots=True, frozen=True, repr=False)
class FloatNumber(Token):
    value: float = 0.0


@dataclass(slots=True, frozen=True, repr=False)
class HexFloat(Token):
    """A C style hexadecimal floating-point literal such as `0x1.8p+3`. Only
    its text is kept: the format it is exact in comes from its context."""


@dataclass(slots=True, frozen=True, repr=False)
class OperandIndex(Token):
    """`#3` -- a reference to an operand of the operation being parsed."""

    index: int = 0


LESS = Token("<")
LBRACKET = Token("[")
RBRACKET = Token("]")
LPAREN = Token("(")
RPAREN = Token(")")
LBRACE = Token("{")
RBRACE = Token("}")
COMMA = Token(",")
COLON = Token(":")
EQUAL = Token("=")
GREATER = Token(">")
PIPE = Token("|")
AT = Token("@")
PERCENT = Token("%")
DOLLAR = Token("$")
CARET = Token("^")
# `!12`, a metadata node of the module's data.
EXCLAIM = Token("!")
NEWLINE = Token("end of line")
EOS = Token("end of input")
ERROR = Token("error")

SINGLE_CHAR_TOKENS = {
    "<": LESS,
    "[": LBRACKET,
    "]": RBRACKET,
    "(": LPAREN,
    ")": RPAREN,
    "{": LBRACE,
    "}": RBRACE,
    ",": COMMA,
    ":": COLON,
    "=": EQUAL,
    ">": GREATER,
    "|": PIPE,
    "@": AT,
    "%": PERCENT,
    "$": DOLLAR,
    "^": CARET,
    "!": EXCLAIM,
}

# Newlines are significant here, so they are not in this set.
SPACES = frozenset(" \t\r\x00")

# Bare identifiers include opcodes, block names and `sub_32bit`. LLVM SSA
# and global names after %/@ also allow hyphens, dollars and hex-escaped quotes.
IDENTIFIER_START = frozenset(ascii_letters + "_.")
IDENTIFIER_REST = frozenset(ascii_letters + digits + "_.")
DIGITS = frozenset(digits)
HEX_DIGITS = frozenset(hexdigits)
HEX_PREFIX = frozenset("xX")


@dataclass(slots=True)
class Scanner:
    """Tokens for the MIR text format.

    A line ends an operation, so `NEWLINE` is a token -- but a run of blank and
    comment lines collapses into one, which is what lets a dump keep its
    pass headers and still scan like a hand-written file.
    """

    _istream: TextIO
    _c: str = field(init=False, default="")
    _line: int = field(init=False, default=1)
    #: Set when a `#` turned out to start `#3` rather than a comment, and the
    #: whitespace before it had already run into an end of line.
    _at_operand_index: bool = field(init=False, default=False)
    #: The token `scan()` returned last, and the line it started on.
    token: Token = field(init=False, default=EOS)
    token_line: int = field(init=False, default=1)
    errors: list[str] = field(init=False, default_factory=list)

    def begin(self) -> None:
        assert self._c == ""
        self._next()

    def _next(self) -> None:
        if self._c == "\n":
            self._line += 1
        self._c = self._istream.read(1)

    def _error(self, message: str) -> Token:
        self.errors.append(f"line {self._line}: {message}")
        return ERROR

    def rest_of_line(self) -> str:
        """The rest of the line after the token just scanned, unscanned, for
        text in another language. Scanning continues with its end."""
        line: list[str] = []
        while self._c not in ("\n", ""):
            line.append(self._c)
            self._next()
        return "".join(line).strip()

    def raw_block(self) -> str:
        """The lines after the `{` just scanned up to one holding only `}`
        and blanks, unscanned, for a block in another language. Scanning
        continues with the end of that `}` line."""
        while self._c in SPACES:
            self._next()
        if self._c not in ("\n", ""):
            self._error("expected the end of the line after '{'")
            return ""
        self._next()
        lines: list[str] = []
        line: list[str] = []
        while True:
            c = self._c
            if c in ("\n", "") and "".join(line).strip() == "}":
                return "".join(f"{text}\n" for text in lines)
            if c == "":
                self._error("missing '}' alone on a line to end the block")
                return ""
            if c == "\n":
                lines.append("".join(line))
                line = []
            else:
                line.append(c)
            self._next()

    def scan(self) -> Token:
        """Scan the next token, remember it in `token`, and return it."""
        token = self._scan()
        self.token = token
        return token

    def _scan(self) -> Token:
        if self._at_operand_index:
            self._at_operand_index = False
            self.token_line = self._line
            return self._scan_operand_index()

        saw_end_of_line = False
        while True:
            c = self._c
            if c == "":
                break
            if c == "\n":
                saw_end_of_line = True
                self._next()
                continue
            if c in SPACES:
                self._next()
                continue
            if c == "#":
                # `#N` is an operand index; comments start with `//`.
                self._next()
                if self._c in DIGITS:
                    self._at_operand_index = True
                    break
                return self._error("MIR comments use '//' instead of '#'")
            if c == "/":
                self._next()
                if self._c != "/":
                    return self._error("unexpected '/' (MIR comments use '//')")
                while self._c != "" and self._c != "\n":
                    self._next()
                continue
            break

        self.token_line = self._line
        if saw_end_of_line:
            # Whatever comes next keeps until the line end has been reported.
            return NEWLINE
        if self._at_operand_index:
            self._at_operand_index = False
            return self._scan_operand_index()

        c = self._c
        if c == "":
            return EOS
        if self.token is AT or self.token is PERCENT:
            if c == '"':
                return self._scan_symbol_string()
            if c in IDENTIFIER_START | {"$", "-"}:
                chars = c
                self._next()
                while self._c in IDENTIFIER_REST | {"$", "-"}:
                    chars += self._c
                    self._next()
                return Name(chars)
        if c in IDENTIFIER_START:
            name = self._scan_identifier()
            if name == "b" and self._c == '"':
                quoted = self._scan_quoted()
                return quoted if quoted is ERROR else QuotedBytes(quoted.text)
            return Name(name)
        if c == '"':
            return self._scan_quoted()
        if c in DIGITS:
            return self._scan_number(negative=False)
        if c in "+-":
            self._next()
            if self._c in IDENTIFIER_START:
                # A signed special value such as `-inf` or `-nan(0x1)`.
                return Name(c + self._scan_identifier())
            if self._c not in DIGITS:
                return self._error(f"stray '{c}'")
            return self._scan_number(negative=c == "-")

        token = SINGLE_CHAR_TOKENS.get(c)
        if token is None:
            return self._error(f"unexpected character '{c}'")
        self._next()
        return token

    def _scan_identifier(self) -> str:
        chars = self._c
        self._next()
        while (c := self._c) in IDENTIFIER_REST:
            chars += c
            self._next()
        return chars

    def _scan_quoted(self) -> Token:
        """A quoted string: `\\"`, `\\\\`, `\\n`, `\\r`, `\\t` and `\\HH`, a
        byte in two hexadecimal digits, as LLVM writes string escapes. The
        bytes are UTF-8, and a byte that is not decodes to a surrogate
        escape, so that a byte string gets every byte back
        (`encode_quoted_bytes()`)."""
        self._next()
        data = bytearray()
        while (c := self._c) != '"':
            if c in ("", "\n"):
                return self._error("unterminated quoted name")
            if c == "\\":
                self._next()
                c = self._c
                if c in HEX_DIGITS:
                    self._next()
                    if self._c not in HEX_DIGITS:
                        return self._error("expected two hex digits in an escape")
                    data.append(int(c + self._c, 16))
                    self._next()
                    continue
                if c not in ('"', "\\", "n", "r", "t"):
                    return self._error(f"unknown escape '\\{c}' in a quoted name")
                c = {"n": "\n", "r": "\r", "t": "\t"}.get(c, c)
            data.extend(c.encode("utf-8", errors="surrogateescape"))
            self._next()
        self._next()
        return QuotedName(data.decode("utf-8", errors="surrogateescape"))

    def _scan_symbol_string(self) -> Token:
        """LLVM symbol strings use hexadecimal byte escapes, including UTF-8."""
        self._next()
        data = bytearray()
        while (c := self._c) != '"':
            if c in ("", "\n"):
                return self._error("unterminated symbol name")
            if c == "\\":
                self._next()
                first = self._c
                if first not in HEX_DIGITS:
                    return self._error("expected two hex digits in symbol escape")
                self._next()
                if self._c not in HEX_DIGITS:
                    return self._error("expected two hex digits in symbol escape")
                data.append(int(first + self._c, 16))
            else:
                data.extend(c.encode("utf-8", errors="surrogateescape"))
            self._next()
        self._next()
        return QuotedName(data.decode("utf-8", errors="surrogateescape"))

    def _scan_operand_index(self) -> Token:
        number = self._scan_number(negative=False)
        if not isinstance(number, Number):
            return number
        return OperandIndex(f"#{number.value}", number.value)

    def _scan_number(self, negative: bool) -> Token:
        chars = self._c
        self._next()
        if chars == "0" and self._c in HEX_PREFIX:
            self._next()
            chars = "0x"
            body = ""
            while (c := self._c) in HEX_DIGITS:
                body += c
                self._next()
            if not body:
                return self._error("'0x' with no digits after it")
            chars += body
            if self._c != "" and self._c in ".pP":
                return self._scan_hex_float(f"-{chars}" if negative else chars)
            value = int(body, 16)
        else:
            while (c := self._c) in DIGITS:
                chars += c
                self._next()
            if self._c in (".", "e", "E"):
                if self._c == ".":
                    chars += self._c
                    self._next()
                    if self._c not in DIGITS:
                        return self._error("expected digits after decimal point")
                    while self._c in DIGITS:
                        chars += self._c
                        self._next()
                if self._c in ("e", "E"):
                    chars += self._c
                    self._next()
                    if self._c in ("+", "-"):
                        chars += self._c
                        self._next()
                    if self._c not in DIGITS:
                        return self._error("expected digits in exponent")
                    while self._c in DIGITS:
                        chars += self._c
                        self._next()
                if negative:
                    chars = "-" + chars
                return FloatNumber(chars, float(chars))
            value = int(chars)

        if negative:
            value = -value
            chars = f"-{chars}"
        return Number(chars, value)

    def _scan_hex_float(self, chars: str) -> Token:
        """The rest of `0x1.8p+3` after its integer digits."""
        if self._c == ".":
            chars += "."
            self._next()
            while self._c in HEX_DIGITS:
                chars += self._c
                self._next()
        if self._c == "" or self._c not in "pP":
            return self._error("hexadecimal floating-point literal needs 'p'")
        chars += "p"
        self._next()
        if self._c != "" and self._c in "+-":
            chars += self._c
            self._next()
        if self._c not in DIGITS:
            return self._error("expected digits in exponent")
        while self._c in DIGITS:
            chars += self._c
            self._next()
        return HexFloat(chars)


def quote_name(name: str) -> str:
    """`name` as the scanner reads it back: as it is if it is an identifier,
    in quotes otherwise."""
    if name and name[0] in IDENTIFIER_START and all(c in IDENTIFIER_REST for c in name):
        return name
    return quote_string(name)


def quote_string(name: str) -> str:
    """A quoted string, including when its contents resemble an identifier."""
    escaped = name.replace("\\", "\\\\").replace('"', '\\"')
    escaped = escaped.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")
    return f'"{escaped}"'


def quote_bytes(data: bytes) -> str:
    """`data` as a byte string `b"..."`, readable where it is text: printable
    ASCII as it is, `\\\\`, `\\"`, `\\n`, `\\r` and `\\t`, and any other
    byte as `\\HH`."""
    parts: list[str] = []
    for byte in data:
        c = chr(byte)
        if c in _NAMED_ESCAPES:
            parts.append(_NAMED_ESCAPES[c])
        elif 0x20 <= byte < 0x7F:
            parts.append(c)
        else:
            parts.append(f"\\{byte:02X}")
    return 'b"' + "".join(parts) + '"'


_NAMED_ESCAPES = {"\\": "\\\\", '"': '\\"', "\n": "\\n", "\r": "\\r", "\t": "\\t"}


def encode_quoted_bytes(text: str) -> bytes:
    """The bytes of the text of a byte string the scanner read
    (`QuotedBytes`, `quote_bytes()`)."""
    return text.encode("utf-8", errors="surrogateescape")


def scan_all(istream: TextIO) -> list[Token]:
    """Every token in the stream, for tests and for debugging the scanner."""
    scanner = Scanner(istream)
    scanner.begin()
    result: list[Token] = []
    while True:
        token = scanner.scan()
        result.append(token)
        if token is EOS or token is ERROR:
            return result
