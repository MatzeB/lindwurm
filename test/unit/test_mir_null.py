"""MIR spells the absence of an attribute value as null."""

from __future__ import annotations

import pytest

from mir_parse.parse import ParseError
from test.mir.fixtures import parse_generic_attribute


def test_none_is_rejected_with_null_hint() -> None:
    with pytest.raises(ParseError, match="'none' is obsolete in MIR; use 'null'"):
        parse_generic_attribute("none")


def test_null_is_the_none_attribute_value() -> None:
    assert parse_generic_attribute("null") is None
