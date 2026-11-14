"""Branch, aggregate and exception properties are explicit typed records."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel.generic_ext_ops import I_ExtractInteger
from isel.rewrite_utils import set_attribute
from llvm_parse.parser import parse
from mir.arbitrary import is_arbitrary_instance
from mir.exceptions import ClauseKind, LandingPadActions, LandingPadClause
from mir.mifunction import (
    MIFunction,
    is_landing_pad,
    landing_pads,
    successor_probabilities,
)
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.print import print_context


def _check(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors


def _text(function: MIFunction) -> str:
    out = StringIO()
    print_function(print_context(out), function)
    return out.getvalue()


def _roundtrip(function: MIFunction) -> MIFunction:
    text = _text(function)
    (restored,) = parse_mir_fragment(StringIO(text))
    assert _text(restored) == text
    _check(function)
    _check(restored)
    return restored


@pytest.mark.parametrize(
    "instruction,opcode",
    [
        ("br i1 %c, label %one, label %two", ops.I_Br),
        ("switch i1 %c, label %one [i1 1, label %two]", ops.I_Switch),
    ],
)
def test_branch_transfer_preserves_hints_and_block_probabilities(
    instruction: str, opcode: MIOperationName
) -> None:
    module = parse(
        StringIO(f"""
      define void @branch(i1 %c) {{
        {instruction}, !unpredictable !0, !prof !1
      one:
        ret void
      two:
        ret void
      }}
      !0 = !{{}}
      !1 = !{{!"branch_weights", i32 9, i32 1}}
    """)
    )
    assert module is not None
    function = _roundtrip(transfer_to_mir(module.functions[0]))
    branch = function.entry().terminator()
    assert branch.name is opcode
    assert branch.props(ops.BranchProperties).unpredictable is True
    assert branch.props(ops.BranchProperties).unpredictable is True
    assert successor_probabilities(function.entry()) is not None
    assert not hasattr(branch.properties, "successor_probabilities")
    assert not hasattr(branch.properties, "attributes")
    assert not hasattr(branch.properties, "source")


def test_aggregate_index_paths_survive_transfer_and_text() -> None:
    module = parse(
        StringIO("""
      define i32 @indices({i32, {i32, i32}} %pair, i32 %x) {
        %a = insertvalue {i32, {i32, i32}} %pair, i32 %x, 1, 0
        %b = extractvalue {i32, {i32, i32}} %a, 1, 0
        ret i32 %b
      }
    """)
    )
    assert module is not None
    function = _roundtrip(transfer_to_mir(module.functions[0]))
    indexed = [
        op
        for op in function.entry()
        if isinstance(op.properties, ops.IndicesProperties)
    ]
    assert len(indexed) == 2
    for operation in indexed:
        assert operation.props(ops.IndicesProperties).indices == (1, 0)
        assert operation.props(ops.IndicesProperties).indices == (1, 0)
        assert not hasattr(operation.properties, "source")


@pytest.mark.parametrize("function_name", ["itanium", "funclets"])
def test_exception_transfer_describes_pads_and_catch_switches(
    function_name: str,
) -> None:
    source = Path(__file__).parents[1] / "llvm_parse" / "exceptions.ll"
    with source.open() as stream:
        module = parse(stream)
    assert module is not None
    llvm_function = next(f for f in module.functions if f.name == function_name)
    function = _roundtrip(transfer_to_mir(llvm_function))
    records = [op for block in function for op in block if op.name is ops.I_CatchSwitch]
    if function_name == "itanium":
        # Each invoke unwinds to a pad of its own, which the unwinder enters
        # with the exception value and which says what it catches.
        assert not records
        cleanup, catch = landing_pads(function)
        assert cleanup == LandingPadActions(True, ())
        assert catch == LandingPadActions(
            True,
            (
                LandingPadClause(ClauseKind.CATCH, ("typeinfo",)),
                LandingPadClause(ClauseKind.CATCH, (None,)),
                LandingPadClause(ClauseKind.FILTER, ("typeinfo",)),
                LandingPadClause(ClauseKind.FILTER, ()),
            ),
        )
        text = _text(function)
        assert " landing_pad(cleanup):" in text
        assert (
            " landing_pad(cleanup, catch @typeinfo, catch null, "
            "filter [@typeinfo], filter []):"
        ) in text
        pads = [block for block in function if is_landing_pad(block)]
        for pad in pads:
            (edge,) = pad.ins
            assert edge is edge.source.outs[1]
            assert edge.source.terminator().name is ops.I_Invoke
            _state, exception = pad.arguments
            assert is_arbitrary_instance(edge.operands[exception.number].value)
            # The pad hands the exception value on to the IR's landing block.
            (out,) = pad.outs
            assert out.operands[-1].value is exception
    else:
        assert len(records) == 2
        local, caller = (op.props(ops.CatchSwitchProperties) for op in records)
        assert local.unwinds_to_caller is False
        assert caller.unwinds_to_caller is True


@pytest.mark.parametrize(
    "opcode,properties",
    [
        (ops.I_Br, ops.BranchProperties(True)),
        (ops.I_Switch, ops.BranchProperties(True)),
        (ops.I_ExtractValue, ops.IndicesProperties((1, 0))),
        (ops.I_InsertValue, ops.IndicesProperties((1, 0))),
        (I_ExtractInteger, ops.IndicesProperties((1,))),
        (ops.I_CatchSwitch, ops.CatchSwitchProperties(True)),
    ],
)
def test_builders_copy_only_same_opcode_and_reject_unknown_fields(
    opcode: MIOperationName, properties: MIOperationProperties
) -> None:
    anchor = Operation(opcode, Block(), properties)
    copied = ops.generic_properties(opcode, {}, anchor)
    assert copied == properties and copied is not properties
    assert not hasattr(copied, "source") and not hasattr(copied, "attributes")
    with pytest.raises(TypeError, match="unexpected_field"):
        ops.generic_properties(opcode, {"unexpected_field": True}, anchor)
    with pytest.raises(AttributeError, match="unexpected_field"):
        set_attribute(anchor, "unexpected_field", True)
    assert ops.generic_properties(ops.I_Freeze, {}, anchor) == MIOperationProperties()


def test_different_indexed_opcode_requires_its_own_path() -> None:
    anchor = Operation(ops.I_InsertValue, Block(), ops.IndicesProperties((1, 0)))
    with pytest.raises(TypeError, match="indices"):
        ops.generic_properties(ops.I_ExtractValue, {}, anchor)
    assert ops.generic_properties(ops.I_ExtractValue, {"indices": (0,)}, anchor) == (
        ops.IndicesProperties((0,))
    )
    branch = Operation(ops.I_Br, Block(), ops.BranchProperties(True))
    assert ops.generic_properties(ops.I_Switch, {}, branch) == ops.BranchProperties()
    assert ops.generic_properties(ops.I_Br, {"unpredictable": False}, branch) == (
        replace(branch.props(ops.BranchProperties), unpredictable=False)
    )
    assert branch.props(ops.BranchProperties).unpredictable is True


@pytest.mark.parametrize("opcode", ["extract_value", "insert_value", "extract_integer"])
def test_parser_requires_an_index_path(opcode: str) -> None:
    with pytest.raises(ParseError, match="indices"):
        parse_mir_fragment(
            StringIO(f"""func @missing {{
  ^entry(%x:llvm<i32>):
    %v:llvm<i32> = g.{opcode} %x
}}
""")
        )


@pytest.mark.parametrize(
    "instruction,message",
    [
        ("g.extract_value [indices=()] %pair", "nonempty tuple"),
        ("g.extract_value [indices=(-1)] %pair", "nonnegative integers"),
        ("g.extract_value [indices=(true)] %pair", "nonnegative integers"),
        ("g.extract_value [indices=0] %pair", "nonempty tuple"),
        ("g.extract_integer [indices=(0, 1)] %wide", "exactly one limb index"),
        ("g.catch_switch [unwinds_to_caller=1]", "unwind marker must be boolean"),
    ],
)
def test_verifier_checks_index_and_exception_property_fields(
    instruction: str, message: str
) -> None:
    terminator = "" if instruction.startswith("g.catch_switch") else "    g.return\n"
    (function,) = parse_mir_fragment(
        StringIO(f"""func @bad {{
  ^entry(%pair:llvm<{{ i32, i32 }}>, %wide:llvm<i128>):
    %v:llvm<i32> = {instruction}
{terminator}    > ^exit
  ^exit:
}}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert any(message in error for error in context.errors), context.errors


@pytest.mark.parametrize(
    "passed,edges,message",
    [
        ("%x", "> ^done %1\n    > ^pad %1, %x", "set by the unwinder"),
        ("%u", "> ^pad %1, %u\n    > ^done %1", "second edge of its invoke"),
    ],
)
def test_verifier_checks_how_a_landing_pad_is_entered(
    passed: str, edges: str, message: str
) -> None:
    (function,) = parse_mir_fragment(
        StringIO(f"""func @bad {{
  ^entry(%0:state, %x:llvm<{{ ptr, i32 }}>, %f:llvm<ptr>):
    %u:llvm<{{ ptr, i32 }}> = g.arbitrary [state]
    %1:state = g.invoke [function_type=llvm<"void ()">] %f, %0
    {edges}
  ^done(%2:state):
    g.return
    > ^exit %2
  ^pad(%3:state, %e:llvm<{{ ptr, i32 }}>) landing_pad(cleanup):
    g.resume %e, %3
  ^exit(%4:state):
}}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert any(message in error for error in context.errors), context.errors
    assert passed


def test_verifier_checks_branch_hint_type() -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @bad {
  ^entry:
    g.br [unpredictable=1]
    > ^exit
  ^exit:
}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert any("unpredictable hint must be boolean" in e for e in context.errors)
