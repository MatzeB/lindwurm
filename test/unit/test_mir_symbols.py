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
from x86.parse import parse_mir
from x86.print import print_context


def _generic(symbol: str) -> str:
    return f"""func @f {{
  ^entry(%x:i32):
    %result:i32 = g.freeze [symbol={symbol}] %x
}}
"""


def _machine(symbol: str) -> str:
    return f"""func @f {{
  ^entry(%flags:x.eflags):
    %result:GR64:sub_8bit = x.SETCCr {symbol} | %flags:x.eflags
}}
"""


@pytest.mark.parametrize(
    "prefix,value",
    [(prefix, value) for prefix, enum in SYMBOL_NAMESPACES.items() for value in enum],
)
def test_generic_named_constants(prefix: str, value: Enum) -> None:
    dialect, kind = prefix
    alias = "g" if dialect == "generic" else "x"
    source = _generic(f"${alias}.{kind}.{value.name.lower()}")
    (function,) = parse_mir_fragment(StringIO(source))
    properties = function.entry().operations[0].properties
    assert isinstance(properties, GenericAttributes)
    assert properties.attributes["symbol"] is value
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


@pytest.mark.parametrize("condition", list(CCODE))
def test_condition_codes_and_registers(condition: CCODE) -> None:
    source = _generic(f"$x.cc.{condition.name.lower()}")
    (function,) = parse_mir_fragment(StringIO(source))
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


@pytest.mark.parametrize(
    "symbol,message",
    [
        ("$z.predicate.slt", "dialect alias 'z' is not imported"),
        ("$g.predicate.unknown", "unknown symbolic constant '$g.predicate.unknown'"),
        ("$x.cc.unknown", "unknown symbolic constant '$x.cc.unknown'"),
        ("$g.predicate.", "unknown symbolic constant '$g.predicate.'"),
        ("$x.rdi", "expected a dialect, kind and name"),
        ("Predicate(SLT)", "unknown attribute kind 'Predicate'"),
    ],
)
def test_bad_symbol_diagnostics(symbol: str, message: str) -> None:
    with pytest.raises(ParseError, match=re.escape(message)):
        parse_mir_fragment(StringIO(_generic(symbol)))


def test_condition_code_requires_its_namespace() -> None:
    with pytest.raises(ParseError, match=re.escape("expected an x86 condition code")):
        parse_mir_fragment(StringIO(_machine("$g.predicate.eq")))
    with pytest.raises(ParseError, match="expected '\\$'"):
        parse_mir_fragment(StringIO(_machine("EQUAL")))


def test_legacy_operation_spelling_names_its_replacement() -> None:
    source = _generic("1").replace("g.freeze", "I_Freeze")
    with pytest.raises(ParseError, match=r"use 'g.freeze'"):
        parse_mir_fragment(StringIO(source))


def test_import_errors_include_the_source_line() -> None:
    target = (
        'target triple = "x86_64-unknown-linux-gnu"\n'
        'target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-'
        'i64:64-i128:128-f80:128-n8:16:32:64-S128"\n'
    )
    with pytest.raises(ParseError, match="line 4: unknown dialect 'llvm'"):
        parse_mir(StringIO(target + "g = import llvm\n"))
    with pytest.raises(ParseError, match="line 5: duplicate dialect alias 'g'"):
        parse_mir(StringIO(target + "g = import generic\ng = import x86\n"))
    with pytest.raises(ParseError, match="line 7: dialect alias 'q' is not imported"):
        parse_mir(
            StringIO(
                target
                + "g = import generic\n"
                + "func @f {\n^entry:\n  q.unreachable\n}\n"
            )
        )


@pytest.mark.parametrize(
    "name", ["simple", "with spaces", "-foo$bar", 'a"b', "c\\d", "é", "", "12", "foo-4"]
)
@pytest.mark.parametrize("offset", [-4, 0, 17])
def test_global_symbols_use_llvm_quoting(name: str, offset: int) -> None:
    symbol = "@" + format_name(name)
    address = symbol + (f" {offset:+d}" if offset else "")
    source = f"""func {symbol} {{
  ^entry:
    %value:GR64 = x.MOV64ri {address}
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
            StringIO("func @f {\n ^entry:\n   %value:GR64 = x.MOV64ri global\n}\n")
        )
