"""MIR string printers use the selected target hooks and stable value names."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import INVALID_VALUE, Block, Operation, OperationName
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, get_value_name, set_value_name
from mir.mistate import type_state
from mir.parse import ParseError
from mir.print import print_function, setup_dunder_str
from test.mir.fixtures import parse_mir_fragment
from x86.gen.instructions import I_MOV32ri
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy
from x86.print import print_context


@pytest.fixture(autouse=True)
def restore_string_printers(monkeypatch: pytest.MonkeyPatch) -> None:
    for cls in (MIFunction, Block, Operation):
        monkeypatch.setattr(cls, "__str__", cls.__str__)


def test_generic_mir_strings_and_reprs() -> None:
    function = MIFunction(container=None)
    function.name = "f"
    entry, exit_block = Block(parent=function), Block(parent=function)
    set_value_name(entry, "entry")
    set_value_name(exit_block, "exit")
    function.blocks.extend((entry, exit_block))
    argument = entry.add_argument(type_state)
    set_value_name(argument, "input")
    operation = Operation(OperationName("step"), entry)
    operation.add_operand(argument)
    result = operation.add_result(type_state)
    set_value_name(result, "output")
    entry.operations.append(operation)
    entry.add_successor(exit_block, [result])
    exit_argument = exit_block.add_argument(type_state)
    set_value_name(exit_argument, "returned")

    setup_dunder_str()
    expected_operation = "%output:state = step %input"
    expected_block = (
        "  ^entry(%input:state):\n"
        "    %output:state = step %input\n"
        "    > ^exit %output\n"
    )
    assert str(operation) == expected_operation
    assert str(entry) == expected_block
    assert str(function) == (
        "func @f {\n" + expected_block + "  ^exit(%returned:state):\n}\n"
    )
    assert str(operation) == expected_operation
    assert str(argument) == "%input"
    assert str(result) == "%output"
    assert repr(function) == "<MIFunction f of 2 blocks>"
    # id-ok: Checks the address-only diagnostic repr, never a lookup key.
    assert repr(entry) == f"<Block at {id(entry):#x}>"
    assert repr(operation) == f"<Operation step in {entry!r}>"


def test_block_and_value_names_share_storage_with_separate_namespaces() -> None:
    function = MIFunction(None)
    first, second = Block(parent=function), Block(parent=function)
    function.blocks.extend((first, second))
    argument = first.add_argument(type_state)
    result = Operation(OperationName("step"), first).add_result(type_state)
    assert set_value_name(first, "same") == "same"
    assert set_value_name(argument, "same") == "same"
    assert set_value_name(second, "same") == "same.0"
    assert set_value_name(result, "same") == "same.0"
    for value in (first, second, argument, result):
        assert get_value_name(value) == function.value_names[value]
    # Names survive reordering and a block that is not in the region list yet.
    function.blocks.reverse()
    unnamed = Block(parent=function)
    assert get_value_name(unnamed) == "block"
    assert get_value_name(unnamed) == "block"
    assert get_value_name(first) == "same"


def test_block_and_value_with_same_name_roundtrip() -> None:
    source = """func @f {
  ^entry(%entry:state):
    x.RET64
    > ^exit %entry
  ^exit(%exit:state):
}
"""
    function = parse_mir_fragment(StringIO(source))[0]
    printed = StringIO()
    print_function(print_context(printed), function)
    assert printed.getvalue() == source
    reparsed = parse_mir_fragment(StringIO(printed.getvalue()))[0]
    for block in reparsed:
        assert get_value_name(block) == get_value_name(block.arguments[0])


def test_x86_strings_include_immediates_addresses_and_frame() -> None:
    module = parse(
        StringIO("""
        declare void @consume(ptr)
        define i32 @f() {
            %slot = alloca i32
            call void @consume(ptr %slot)
            ret i32 42
        }
    """)
    )
    assert module is not None
    llvm_function = module.functions[1]
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    constant = next(
        operation
        for block in function
        for operation in block
        if operation.name is I_MOV32ri
    )
    setup_dunder_str(print_context)
    instruction_text = str(constant)
    assert "MOV32ri [42]" in instruction_text
    assert ":x.gr64<sub_32bit>" in instruction_text
    function_text = str(function)
    assert instruction_text in function_text
    assert "consume@PLT" in function_text
    assert "frame {" in function_text
    assert "size=4, align=4" in function_text
    assert str(constant) == instruction_text
    assert str(function) == function_text

    setup_dunder_str()
    assert "MOV32ri" in str(constant)
    assert "42" not in str(constant)
    setup_dunder_str(print_context)
    assert str(constant) == instruction_text


def test_detached_objects_print_without_a_function() -> None:
    setup_dunder_str()
    operation = Operation(OperationName("step"))
    operation.add_result(type_state)
    operation.add_operand(INVALID_VALUE)
    assert str(operation) == "%$disconnected$:state = step $INVALID_VALUE"
    assert str(Block()) == '  ^"$disconnected$":\n'
    assert str(MIFunction(container=None)) == 'func @"" {\n}\n'


def test_unset_operation_and_edge_operands_roundtrip() -> None:
    source = """func @f {
  ^entry:
    %v:x.gr64 = x.MOV64rr $INVALID_VALUE
    x.RET64
    > ^exit $INVALID_VALUE
  ^exit(%result:x.gr64):
}
"""
    function = parse_mir_fragment(StringIO(source))[0]
    assert function.entry().operations[0].operands[0].value is INVALID_VALUE
    assert function.entry().outs[0].operands[0].value is INVALID_VALUE
    printed = StringIO()
    print_function(print_context(printed), function)
    assert printed.getvalue() == source
    assert not INVALID_VALUE.uses


def test_explicit_block_exits_reparse() -> None:
    path = Path(__file__).parents[1] / "mir/schedule.mi"
    with path.open() as stream:
        (function,) = parse_mir_fragment(stream)
    printed = StringIO()
    print_function(print_context(printed), function)
    assert "\n    > ^exit " in printed.getvalue()
    (reparsed,) = parse_mir_fragment(StringIO(printed.getvalue()))
    again = StringIO()
    print_function(print_context(again), reparsed)
    assert again.getvalue() == printed.getvalue()


@pytest.mark.parametrize("edge", ["> exit: s", "exit: s", "exit s"])
def test_old_edge_syntax_is_rejected(edge: str) -> None:
    with pytest.raises(ParseError):
        parse_mir_fragment(
            StringIO(f"""func @f {{
  ^entry(%s:state):
    x.RET64
    {edge}
  ^exit(%out:state):
}}
""")
        )


def test_quoted_empty_edge_roundtrip() -> None:
    source = """func @f {
  ^entry:
    x.RET64
    > ^"exit block"
  ^"exit block":
}
"""
    (function,) = parse_mir_fragment(StringIO(source))
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


def test_context_is_optional_and_zero_block_functions_roundtrip() -> None:
    source = "func @empty {\n}\n"
    (function,) = parse_mir_fragment(StringIO(source))
    assert not function.capture_metadata
    assert not function.blocks
    out = StringIO()
    print_function(print_context(out), function)
    assert out.getvalue() == source


def test_mir_comments_use_slashes_and_preserve_slashes_in_strings() -> None:
    source = """// leading comment
func @f {
  context {
    version: 1,
    source: "declare void @f() ; https://example.test/path",
    policy: {}
  }
  ^entry:
    x.RET64
}
"""
    (function,) = parse_mir_fragment(StringIO(source))
    assert "https://example.test/path" in str(function.capture_metadata["source"])


def test_hash_comments_are_rejected() -> None:
    with pytest.raises(ParseError, match="comments use '//'"):
        parse_mir_fragment(StringIO("# old comment\nfunc @f {\n}\n"))


def test_braced_block_bodies_are_rejected() -> None:
    with pytest.raises(ParseError, match="block bodies no longer use braces"):
        parse_mir_fragment(StringIO("func @f {\n  entry {\n  }\n}\n"))
