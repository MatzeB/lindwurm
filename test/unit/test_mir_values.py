"""SSA names, register constraints and constants occupy distinct namespaces."""

from __future__ import annotations

import re
from io import StringIO

import pytest

from llvm_print.print import format_name
from mir.mifunction import get_value_name
from mir.parse import ParseError
from mir.print import print_function
from test.mir.fixtures import parse_mir_fragment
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
  entry({value}:i32) {{
    %result:i32 = I_Freeze {value}
  }}
}}
"""
    assert _print(source) == source


def test_numbering_follows_definitions_even_with_forward_uses() -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @f {
  entry(%state:state, %x:i32) {
    %first:i32 = I_Add %later, %x
    %later:i32 = I_IntConstant [value=7]
  }
}
""")
    )
    block = function.entry()
    unnamed = [block.arguments[0], *(op.results[0] for op in block)]
    for value in unnamed:
        function.names.remove(function.value_names.pop(id(value)))
    assert get_value_name(unnamed[-1]) == "2"
    output = StringIO()
    print_function(print_context(output), function)
    text = output.getvalue()
    assert "entry(%0:state, %x:i32)" in text
    assert "%1:i32 = I_Add %2, %x" in text
    assert "%2:i32 = I_IntConstant" in text
    assert _print(text) == text


@pytest.mark.parametrize(
    "line, message",
    [
        ("v:GR64 = MOV64ri 1", "result names require '%'"),
        ("%v:GR64 = MOV64rr input:GR64", "expected SSA value '%name'"),
        ("%v:%RDI = MOV64ri 1", "physical registers use '$'"),
        ("%v:GR64@sub_32bit = MOV32ri 1", "subregister annotations use :"),
        ("%v:i1 = I_ICmp [pred=%P.EQ]", "named constants use '$namespace.name'"),
    ],
)
def test_old_spellings_have_clear_errors(line: str, message: str) -> None:
    source = f"func @f {{\n entry {{\n {line}\n }}\n}}\n"
    with pytest.raises(ParseError, match=re.escape(message)):
        _print(source)


def test_assigned_register_retains_its_class() -> None:
    source = """func @f {
  entry(%x:$RDI) {
    %value:GR64_NOSP[$RAX]:sub_32bit = MOV32rr %x:GR64:sub_32bit
  }
}
"""
    assert _print(source) == source


def test_quoted_numeric_name_is_distinct_from_numbered_value() -> None:
    source = """func @f {
  entry(%"0":i32, %0:i32) {
    %result:i32 = I_Add %"0", %0
  }
}
"""
    assert _print(source) == source
