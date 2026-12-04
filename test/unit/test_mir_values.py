"""SSA names, register constraints and constants occupy distinct namespaces."""

from __future__ import annotations

import re
from io import StringIO

import pytest

from ir.ir import Block
from llvm_print.print import format_name
from mir.mifunction import MIFunction, get_value_name, set_value_name
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment
from x86.parse import parse_mir
from x86.print import print_context


def _print(source: str) -> str:
    (function,) = parse_mir_fragment(StringIO(source))
    output = StringIO()
    print_function(print_context(output), function)
    return output.getvalue()


@pytest.mark.parametrize("name", ["x", "a-b$c", "two words", 'a"b', "é", "12", ""])
def test_named_values_use_llvm_quoting(name: str) -> None:
    value = "%" + format_name(name)
    source = f"""func @f {{
  ^entry({value}:llvm<i32>):
    %result:llvm<i32> = g.freeze {value}
}}
"""
    assert _print(source) == source


def test_block_names_skip_reserved_suffixes_in_order() -> None:
    function = MIFunction(None)
    requests = ["pad.1", "pad", "pad", "pad.3", "pad", "pad", "pad"]
    labels = [set_value_name(Block(parent=function), name) for name in requests]
    assert labels == ["pad.1", "pad", "pad.0", "pad.3", "pad.2", "pad.4", "pad.5"]


def test_numbering_follows_the_printed_order_of_a_forward_use() -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @f {
  ^entry(%state:state, %x:llvm<i32>):
    %first:llvm<i32> = g.add %later, %x
    %later:llvm<i32> = g.iconst [7]
}
""")
    )
    block = function.entry()
    unnamed = [block.arguments[0], *(op.results[0] for op in block)]
    for value in unnamed:
        function.names.remove(function.value_names.pop(value))
    # The list has the use in front of its definition; a dump of
    # unscheduled MIR shows the definition first and numbers it first.
    assert get_value_name(unnamed[-1]) == "1"
    output = StringIO()
    print_function(print_context(output), function)
    text = output.getvalue()
    assert "^entry(%0:state, %x:llvm<i32>):" in text
    assert text.index("%1:llvm<i32> = g.iconst") < text.index(
        "%2:llvm<i32> = g.add %1, %x"
    )
    assert _print(text) == text


@pytest.mark.parametrize(
    "line, message",
    [
        ("v:x.gr64 = MOV64ri 1", "result names require '%'"),
        ("%v:x.gr64 = x.MOV64rr input:x.gr64", "expected SSA value '%name'"),
        ("%v:%RDI = x.MOV64ri [1]", "physical registers use '$'"),
        ("%v:x.gr64:sub_32bit = x.MOV32ri [1]", "subregister indices use"),
        ("%v:llvm<i1> = g.icmp [pred=%P.EQ]", "named constants use '$namespace.name'"),
        ("%v:x.gr64 = x.MOV64ri 1", "x86 properties are written '[value, ...]'"),
        (
            "%v:x.gr64<sub_32bit>, %f:x.eflags = x.ADD32ri [7] | %v:x.gr64<sub_32bit>",
            "no '|' after x86 properties",
        ),
    ],
)
def test_old_spellings_have_clear_errors(line: str, message: str) -> None:
    source = f"func @f {{\n ^entry:\n    {line}\n}}\n"
    with pytest.raises(ParseError, match=re.escape(message)):
        _print(source)


def test_assigned_register_retains_its_class() -> None:
    source = """func @f {
  ^entry(%x:x.rdi):
    %value:x.gr64_nosp<sub_32bit>[x.rax] = x.MOV32rr %x:x.gr64<sub_32bit>
}
"""
    assert _print(source) == source


def test_quoted_numeric_name_is_distinct_from_numbered_value() -> None:
    source = """func @f {
  ^entry(%"0":llvm<i32>, %0:llvm<i32>):
    %result:llvm<i32> = g.add %"0", %0
}
"""
    assert _print(source) == source


def test_a_dialect_may_be_imported_before_its_first_use() -> None:
    """A dump written function by function imports x86 where it starts."""
    source = """target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e"
g = import generic
func @first {
  ^entry(%0:state):
    g.return
    > ^exit %0
  ^exit(%1:state):
}
x = import x86
func @second {
  ^entry(%0:state, %x:x.rdi):
    x.RET64
    > ^exit %0
  ^exit(%1:state):
}
"""
    first, second = parse_mir(StringIO(source)).functions
    assert (first.name, second.name) == ("first", "second")
