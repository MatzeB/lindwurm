"""MIR spells the absence of an attribute value as null."""

from __future__ import annotations

from io import StringIO

import pytest

from isel.generic_ops import GenericAttributes
from mir.parse import ParseError
from test.mir.fixtures import parse_mir_fragment


def test_none_is_rejected_with_null_hint() -> None:
    source = """func @f {
  ^entry(%condition:llvm<i1>, %x:llvm<i32>):
    %result:llvm<i32> = g.select [symbol=none] %condition, %x, %x
}
"""
    with pytest.raises(ParseError, match="'none' is obsolete in MIR; use 'null'"):
        parse_mir_fragment(StringIO(source))


def test_null_is_the_none_attribute_value() -> None:
    source = """func @f {
  ^entry(%condition:llvm<i1>, %x:llvm<i32>):
    %result:llvm<i32> = g.select [symbol=null] %condition, %x, %x
}
"""
    (function,) = parse_mir_fragment(StringIO(source))
    assert (
        function.entry().operations[0].props(GenericAttributes).attributes["symbol"]
        is None
    )
