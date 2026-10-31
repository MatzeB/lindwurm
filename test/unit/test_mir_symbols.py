"""Named MIR constants round-trip with namespaces distinct from registers."""

from __future__ import annotations

import re
from enum import Enum
from io import StringIO

import pytest

from isel.generic_ops import GenericAttributes
from isel.generic_symbols import SYMBOL_NAMESPACES, UNQUALIFIED_SYMBOLS
from llvm_print.print import format_name
from mir.parse import ParseError
from mir.print import print_function
from test.mir.fixtures import parse_mir_fragment
from x86.parse import parse_mir
from x86.print import print_context


def _generic(symbol: str) -> str:
    return f"""func @f {{
  ^entry(%condition:llvm<i1>, %x:llvm<i32>):
    %result:llvm<i32> = g.select [symbol={symbol}] %condition, %x, %x
}}
"""


def _machine(symbol: str) -> str:
    return f"""func @f {{
  ^entry(%flags:x.eflags):
    %result:x.gr64<sub_8bit> = x.SETCCr [{symbol}] %flags:x.eflags
}}
"""


@pytest.mark.parametrize(
    "dialect,kind,unqualified,value",
    [
        (dialect, kind, unqualified, value)
        for (dialect, kind), (enum, unqualified) in SYMBOL_NAMESPACES.items()
        for value in enum
    ],
)
def test_generic_named_constants(
    dialect: str, kind: str, unqualified: bool, value: Enum
) -> None:
    alias = "g" if dialect == "generic" else "x"
    member = value.name.lower()
    text = f"${alias}.{member}" if unqualified else f"${alias}.{kind}.{member}"
    source = _generic(f"${alias}.{kind}.{member}")
    (function,) = parse_mir_fragment(StringIO(source))
    properties = function.entry().operations[0].properties
    assert isinstance(properties, GenericAttributes)
    assert properties.attributes["symbol"] is value
    out = StringIO()
    print_function(print_context(out), function)
    assert f"symbol={text}" in out.getvalue()


@pytest.mark.parametrize(
    "symbol,message",
    [
        ("$z.predicate.slt", "dialect alias 'z' is not imported"),
        ("$g.unknown", "unknown symbolic constant '$g.unknown'"),
        ("$x.unknown", "unknown symbolic constant '$x.unknown'"),
        ("$g.", "unknown symbolic constant '$g.'"),
        ("$x.rdi", "unknown symbolic constant '$x.rdi'"),
        ("Predicate(SLT)", "unknown attribute kind 'Predicate'"),
    ],
)
def test_bad_symbol_diagnostics(symbol: str, message: str) -> None:
    with pytest.raises(ParseError, match=re.escape(message)):
        parse_mir_fragment(StringIO(_generic(symbol)))


def test_unqualified_members_are_pairwise_distinct_per_dialect() -> None:
    for dialect in ("generic", "x86"):
        members = [
            value.name.lower()
            for (kind_dialect, _kind), (enum, unqualified) in SYMBOL_NAMESPACES.items()
            if kind_dialect == dialect and unqualified
            for value in enum
        ]
        assert len(members) == len(set(members))
        assert all((dialect, member) in UNQUALIFIED_SYMBOLS for member in members)


def test_qualified_alias_of_unqualified_constant_prints_canonically() -> None:
    source = _generic("$g.predicate.slt")
    (function,) = parse_mir_fragment(StringIO(source))
    out = StringIO()
    print_function(print_context(out), function)
    assert "symbol=$g.slt" in out.getvalue()


def test_condition_code_requires_its_namespace() -> None:
    with pytest.raises(ParseError, match=re.escape("expected an x86 condition code")):
        parse_mir_fragment(StringIO(_machine("$g.eq")))
    with pytest.raises(ParseError, match="expected '\\$'"):
        parse_mir_fragment(StringIO(_machine("EQUAL")))


def test_legacy_operation_spelling_names_its_replacement() -> None:
    source = _generic("1").replace("g.select", "I_Select")
    with pytest.raises(ParseError, match=r"use 'g.select'"):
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
    %value:x.gr64 = x.MOV64ri [{address}]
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
            StringIO("func @f {\n ^entry:\n   %value:x.gr64 = x.MOV64ri [global]\n}\n")
        )
