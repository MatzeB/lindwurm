"""Byte strings in MIR text (`b"..."`, the byte properties of
`g.inline_asm_call` and atomics): text stays readable, and every byte value
reads back unchanged."""

from __future__ import annotations

from io import StringIO

import pytest

from mir_parse.scan import (
    ERROR,
    Name,
    QuotedBytes,
    QuotedName,
    encode_quoted_bytes,
    quote_bytes,
    scan_all,
)


def _read(text: str) -> bytes:
    tokens = scan_all(StringIO(text))
    assert isinstance(tokens[0], QuotedBytes), tokens
    return encode_quoted_bytes(tokens[0].text)


@pytest.mark.parametrize(
    ("data", "quoted"),
    [
        (b"", 'b""'),
        (b"addl $$1, $0\n\tretq", 'b"addl $$1, $0\\n\\tretq"'),
        (b'a"b\\c\r', 'b"a\\"b\\\\c\\r"'),
        (b"\x00\x1f\x7f\x80\xff", 'b"\\00\\1F\\7F\\80\\FF"'),
        ("é".encode(), 'b"\\C3\\A9"'),
    ],
)
def test_quote_bytes(data: bytes, quoted: str) -> None:
    assert quote_bytes(data) == quoted
    assert _read(quoted) == data


def test_every_byte_reads_back() -> None:
    data = bytes(range(256))
    assert _read(quote_bytes(data)) == data


def test_literal_text_is_utf8() -> None:
    assert _read('b"é \\41"') == "é A".encode()


def test_a_string_and_a_name_b_stay_what_they_are() -> None:
    tokens = scan_all(StringIO('"text" b "x" bb"y"'))
    assert isinstance(tokens[0], QuotedName)
    assert type(tokens[1]) is Name and tokens[1].text == "b"
    assert isinstance(tokens[2], QuotedName)
    assert type(tokens[3]) is Name and tokens[3].text == "bb"
    assert isinstance(tokens[4], QuotedName)


def test_lone_hex_digit_is_rejected() -> None:
    assert ERROR in scan_all(StringIO('b"\\4x"'))
