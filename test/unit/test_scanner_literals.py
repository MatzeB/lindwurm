from __future__ import annotations

from io import StringIO

import pytest

from llvm_parse.identifiers import id_x86_fp80
from llvm_parse.scanner import Scanner
from llvm_parse.tokens import (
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
    dotdotdot,
    eos,
    exclaim,
    lcurly,
)


def _scan_all(text: str) -> tuple[list[Token], bool]:
    scanner = Scanner(StringIO(text))
    scanner.begin()
    tokens = []
    while (token := scanner.scan()) is not eos:
        tokens.append(token)
    return tokens, scanner.had_error()


def _scan(text: str) -> list[Token]:
    tokens, had_error = _scan_all(text)
    assert not had_error
    return tokens


@pytest.mark.parametrize(
    "text, token",
    [
        ("42", IntegerLiteral(42)),
        ("-7", IntegerLiteral(-7)),
        ("u0xFF", IntegerLiteral(255)),
        # Signed at the width of the highest set bit, so never positive.
        ("s0xFF", IntegerLiteral(-1)),
        ("s0x7F", IntegerLiteral(-1)),
        ("s0x0", IntegerLiteral(0)),
        ("1.5", FloatLiteral("1.5")),
        ("-2.", FloatLiteral("-2.")),
        ("+1.0e-05", FloatLiteral("+1.0e-05")),
        ("0x1.8p+1", FloatLiteral("0x1.8p+1")),
        ("-0x1.p-3", FloatLiteral("-0x1.p-3")),
        ("+inf", FloatLiteral("+inf")),
        ("-qnan", FloatLiteral("-qnan")),
        ("+snan(0x1F)", FloatLiteral("+snan(0x1F)")),
        ("0x400921FB54442D18", HexDoubleLiteral(0x400921FB54442D18)),
        (
            "0xK4000C90FDAA22168C235",
            FloatBitsLiteral("0xK", 0x4000C90FDAA22168C235, 80),
        ),
        # Low half first.
        (
            "0xL00000000000000014000000000000000",
            FloatBitsLiteral("0xL", (0x4000 << 112) | 1, 128),
        ),
        ("0xH3C00", FloatBitsLiteral("0xH", 0x3C00, 16)),
        ("0xR3F80", FloatBitsLiteral("0xR", 0x3F80, 16)),
        ("f0x3F800000", FloatBitsLiteral("f0x", 0x3F800000, 32)),
        ("i32", INumber(32)),
        ("b8", BNumber(8)),
        ("x86_fp80", id_x86_fp80),
        ("DW_TAG_member", Identifier("DW_TAG_member")),
        ("@name", Symbol("name")),
        ('@"two words"', Symbol("two words")),
        ('@"\\01raw"', Symbol("\x01raw")),
        ("@12", SymbolID(12)),
        ("%name", ValueName("name")),
        ('%"two words"', ValueName("two words")),
        ("%3", ValueID(3)),
        ("$group", ComdatName("group")),
        ('$"two words"', ComdatName("two words")),
        ("#4", AttrGroupID(4)),
        ("#dbg_value", DbgRecordName("dbg_value")),
        ("^12", SummaryID(12)),
        ("!dbg", MetadataName("dbg")),
        ("!llvm.module.flags", MetadataName("llvm.module.flags")),
        ("!with\\20space", MetadataName("with space")),
        ("for.body:", Label("for.body")),
        ("entry-1:", Label("entry-1")),
        ('"quoted label":', Label("quoted label")),
        ("12:", LabelID(12)),
        # A label may start like a number without being one.
        ("-3:", Label("-3")),
        ("-N-:", Label("-N-")),
        ("1st:", Label("1st")),
        ("-3x.y:", Label("-3x.y")),
        ("$dollar:", Label("$dollar")),
    ],
)
def test_single_token(text: str, token: Token) -> None:
    assert _scan(text) == [token]


def test_keyword_ends_where_a_label_would_go_on() -> None:
    # `i32-1` could be the start of a label, but no colon follows.
    assert _scan("i32-1") == [INumber(32), IntegerLiteral(-1)]
    assert _scan("i32-1:") == [Label("i32-1")]


def test_exclaim_stands_alone_in_front_of_numbers_and_strings() -> None:
    assert _scan('!0 !{ !"s"') == [
        exclaim,
        IntegerLiteral(0),
        exclaim,
        lcurly,
        exclaim,
        StringLiteral(b"s"),
    ]


def test_integer_is_not_glued_to_varargs() -> None:
    assert _scan("1...") == [IntegerLiteral(1), dotdotdot]


@pytest.mark.parametrize(
    "text", ["0x", "0xK", "0xH12345", "+", "-nan(1)", "+5", "@", "# ", "^x"]
)
def test_malformed(text: str) -> None:
    _tokens, had_error = _scan_all(text)
    assert had_error
