"""MIR context data has a canonical printer and strict, located syntax errors."""

from __future__ import annotations

from io import StringIO

import pytest

from mir.data import DataValue, format_data, parse_data
from mir.parse import ParseContext, ParseError, Parser
from mir.scan import EOS, Scanner


def _read(text: str) -> DataValue:
    scanner = Scanner(StringIO(text))
    scanner.begin()
    parser = Parser(scanner, ParseContext())
    parser.advance()
    value = parse_data(parser)
    parser.skip_newlines()
    parser.expect(EOS)
    return value


@pytest.mark.parametrize(
    "value",
    [
        None,
        True,
        False,
        0,
        -19,
        1 << 200,
        0.125,
        -2.5e-30,
        "",
        'a"b\\c\nd\t',
        [],
        {},
        [None, True, "RDI", -1],
        {"plain": {"not plain": [1, 2]}},
        [{"x": 1}, {"x": 2}],
        list(range(60)),
    ],
)
def test_data_roundtrip(value: DataValue) -> None:
    printed = format_data(value)
    assert _read(printed) == value
    assert format_data(_read(printed)) == printed


def test_objects_are_one_key_per_line_and_short_arrays_stay_inline() -> None:
    assert format_data({"abi": {"arguments": ["RDI", "RSI"], "call": None}}) == (
        '{\n  abi: {\n    arguments: ["RDI", "RSI"],\n    call: null,\n  },\n}'
    )
    assert _read("{key: [1, 2,],}") == {"key": [1, 2]}


@pytest.mark.parametrize(
    "text,message",
    [
        ("{\n key: 1,\n key: 2,\n}", "line 3: duplicate context key 'key'"),
        ("{\n key=1,\n}", "line 2: expected ':'"),
        ("{\n key: bare,\n}", "line 2: expected a context value"),
        ("[\n 1 2\n]", "line 2: expected ']'"),
        ("{\n key: [1,\n}", "line 3: expected a context value"),
        ("{\n key: 1,\n", "line 3: expected a context object key"),
        ("1e999", "line 1: context numbers must be finite"),
    ],
)
def test_data_errors_include_lines(text: str, message: str) -> None:
    with pytest.raises(ParseError) as error:
        _read(text)
    assert message in str(error.value)


@pytest.mark.parametrize("value", [float("inf"), float("nan")])
def test_nonfinite_numbers_are_rejected(value: float) -> None:
    with pytest.raises(ValueError, match="finite"):
        format_data(value)
