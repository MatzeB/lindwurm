"""Nested context values: JSON data with identifier keys and trailing commas.

Objects print one key per line, in insertion order. Short arrays stay inline;
long or nested arrays use one item per line. Strings use MIR string escapes.
Finite floating-point numbers are supported for target-policy thresholds.
"""

from __future__ import annotations

import math
from typing import TYPE_CHECKING

from .scan import (
    COLON,
    COMMA,
    LBRACE,
    LBRACKET,
    RBRACE,
    RBRACKET,
    FloatNumber,
    Name,
    Number,
    QuotedName,
    quote_name,
    quote_string,
)

if TYPE_CHECKING:
    from .parse import Parser

type DataValue = (
    bool | int | float | str | list[DataValue] | dict[str, DataValue] | None
)


def format_data(value: DataValue, indent: int = 0) -> str:
    """Canonical, diff-friendly text, independent of target interpretation."""
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        return quote_string(value)
    if isinstance(value, (int, float)):
        if isinstance(value, float) and not math.isfinite(value):
            raise ValueError("context numbers must be finite")
        return str(value)
    padding = " " * indent
    child = " " * (indent + 2)
    if isinstance(value, dict):
        if not value:
            return "{}"
        entries = [
            f"{child}{quote_name(key)}: {format_data(item, indent + 2)},"
            for key, item in value.items()
        ]
        return "{\n" + "\n".join(entries) + "\n" + padding + "}"
    if isinstance(value, list):
        parts = [format_data(item, indent + 2) for item in value]
        inline = "[" + ", ".join(parts) + "]"
        if "\n" not in inline and len(inline) + indent <= 78:
            return inline
        return (
            "[\n"
            + "\n".join(child + part + "," for part in parts)
            + "\n"
            + padding
            + "]"
        )
    raise ValueError(f"unsupported context value: {type(value).__name__}")


def parse_data(parse: Parser) -> DataValue:
    """Read one value; all syntax failures retain the scanner's line number."""
    parse.skip_newlines()
    token = parse.token
    if isinstance(token, QuotedName):
        parse.advance()
        return token.text
    if isinstance(token, FloatNumber):
        if not math.isfinite(token.value):
            raise parse.fail("context numbers must be finite")
        parse.advance()
        return token.value
    if isinstance(token, Number):
        parse.advance()
        return token.value
    if type(token) is Name and token.text in ("true", "false", "null"):
        parse.advance()
        return {"true": True, "false": False, "null": None}[token.text]
    if parse.maybe(LBRACE):
        result: dict[str, DataValue] = {}
        parse.skip_newlines()
        while not parse.maybe(RBRACE):
            key = parse.expect_name("a context object key")
            if key in result:
                raise parse.fail(f"duplicate context key '{key}'")
            parse.expect(COLON)
            result[key] = parse_data(parse)
            parse.skip_newlines()
            if not parse.maybe(COMMA):
                parse.expect(RBRACE)
                break
            parse.skip_newlines()
        return result
    if parse.maybe(LBRACKET):
        items: list[DataValue] = []
        parse.skip_newlines()
        while not parse.maybe(RBRACKET):
            items.append(parse_data(parse))
            parse.skip_newlines()
            if not parse.maybe(COMMA):
                parse.expect(RBRACKET)
                break
            parse.skip_newlines()
        return items
    raise parse.fail(f"expected a context value, got '{token.text}'")


def data_string(data: dict[str, DataValue], key: str, default: str = "") -> str:
    value = data.get(key, default)
    if not isinstance(value, str):
        raise ValueError(f"context '{key}' must be a string")
    return value
