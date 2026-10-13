"""Named MIR constants round-trip with namespaces distinct from registers."""

from __future__ import annotations

import re
from enum import Enum
from io import StringIO

import pytest

from isel.generic_ops import GenericAttributes
from isel.generic_symbols import SYMBOL_NAMESPACES
from llvm_print.print import format_name
from mir.parse import ParseError
from mir.print import print_function
from test.mir.fixtures import parse_mir_fragment
from x86.operands import CCODE
from x86.print import print_context


def _generic(symbol: str) -> str:
    return f"""func @f {{
  entry(%x:i32) {{
    %result:i32 = I_Freeze [symbol={symbol}] %x
  }}
}}
"""


def _machine(symbol: str) -> str:
    return f"""func @f {{
  entry(%flags:$EFLAGS) {{
    %result:GR64:sub_8bit = SETCCr {symbol} | %flags:$EFLAGS
  }}
}}
"""


@pytest.mark.parametrize(
    "prefix,value",
    [(prefix, value) for prefix, enum in SYMBOL_NAMESPACES.items() for value in enum],
)
def test_generic_named_constants(prefix: str, value: Enum) -> None:
    source = _generic(f"${prefix}.{value.name}")
    (function,) = parse_mir_fragment(StringIO(source))
    properties = function.entry().operations[0].properties
    assert isinstance(properties, GenericAttributes)
    assert properties.attributes["symbol"] is value
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


@pytest.mark.parametrize("condition", list(CCODE))
def test_condition_codes_and_registers(condition: CCODE) -> None:
    source = _machine(f"$CC.{condition.name}")
    (function,) = parse_mir_fragment(StringIO(source))
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


@pytest.mark.parametrize(
    "symbol,message",
    [
        ("$Unknown.SLT", "unknown symbolic constant namespace 'Unknown'"),
        ("$P.UNKNOWN", "unknown symbolic constant '$P.UNKNOWN'"),
        ("$CC.UNKNOWN", "unknown symbolic constant '$CC.UNKNOWN'"),
        ("$P.", "unknown symbolic constant '$P.'"),
        ("$RDI", "expected a symbolic constant namespace in '$RDI'"),
        ("Predicate(SLT)", "unknown attribute kind 'Predicate'"),
    ],
)
def test_bad_symbol_diagnostics(symbol: str, message: str) -> None:
    with pytest.raises(ParseError, match=re.escape(message)):
        parse_mir_fragment(StringIO(_generic(symbol)))


def test_condition_code_requires_its_namespace() -> None:
    with pytest.raises(ParseError, match=re.escape("expected a $CC condition code")):
        parse_mir_fragment(StringIO(_machine("$P.EQ")))
    with pytest.raises(ParseError, match="expected '\\$'"):
        parse_mir_fragment(StringIO(_machine("EQUAL")))


@pytest.mark.parametrize(
    "name", ["simple", "with spaces", "-foo$bar", 'a"b', "c\\d", "é", "", "12", "foo-4"]
)
@pytest.mark.parametrize("offset", [-4, 0, 17])
def test_global_symbols_use_llvm_quoting(name: str, offset: int) -> None:
    symbol = "@" + format_name(name)
    address = symbol + (f" {offset:+d}" if offset else "")
    source = f"""func {symbol} {{
  entry {{
    %value:GR64 = MOV64ri {address}
  }}
}}
"""
    (function,) = parse_mir_fragment(StringIO(source))
    assert function.name == name
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


def test_bare_global_symbol_is_rejected() -> None:
    with pytest.raises(ParseError, match="globals require @"):
        parse_mir_fragment(
            StringIO("func @f {\n entry {\n %value:GR64 = MOV64ri global\n }\n}\n")
        )
