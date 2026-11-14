"""Debug records complete the typed generic property schemas."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation, OperationName
from isel import generic_ops as ops
from isel.rewrite_utils import set_attribute
from llvm_ir.instructions import DbgRecord
from llvm_ir.thread_local import ThreadLocalMode
from llvm_parse.parser import parse
from mir.mioperation import MI_OPERATION, MIOperationName, MIOperationProperties
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86 import generic_ops as xg
from x86.print import print_context


def test_debug_record_transfer_preserves_kind_and_metadata_operands() -> None:
    path = Path(__file__).parents[1] / "llvm_parse" / "debug_records.ll"
    with path.open() as stream:
        module = parse(stream)
    assert module is not None
    llvm_function = next(f for f in module.functions if f.name == "records")
    records = [
        i
        for b in llvm_function.basic_blocks
        for i in b.instructions
        if isinstance(i, DbgRecord)
    ]
    expected = [(r.kind, len(r.operands)) for r in records]
    assert len(expected) == 6
    function = transfer_to_mir(llvm_function)
    for _ in range(2):
        actual = [
            op for block in function for op in block if op.name is ops.I_DbgRecord
        ]
        assert [
            (op.props(ops.DbgRecordProperties).kind, len(op.operands)) for op in actual
        ] == expected
        for operation in actual:
            assert (
                operation.props(ops.DbgRecordProperties).kind
                == operation.props(ops.DbgRecordProperties).kind
            )
            assert all(
                op.value.owner.name is ops.I_MetadataAsValue
                for op in operation.operands
            )
            assert not hasattr(operation.properties, "source")
            assert not hasattr(operation.properties, "attributes")
        context = MIVerifyContext()
        check_function(context, function)
        assert not context.errors
        out = StringIO()
        print_function(print_context(out), function)
        text = out.getvalue()
        assert 'g.dbg_record [kind="dbg_value"]' in text
        (function,) = parse_mir_fragment(StringIO(text))
        again = StringIO()
        print_function(print_context(again), function)
        assert again.getvalue() == text


def test_debug_record_builders_require_kind_and_copy_records() -> None:
    properties = ops.DbgRecordProperties("dbg_value")
    origin = Operation(ops.I_DbgRecord, Block(), properties)
    copied = ops.generic_properties(ops.I_DbgRecord, {}, origin)
    assert copied == properties and copied is not properties
    changed = ops.generic_properties(ops.I_DbgRecord, {"kind": "dbg_assign"}, origin)
    assert changed == replace(properties, kind="dbg_assign")
    set_attribute(origin, "kind", "dbg_label")
    assert properties.kind == "dbg_label"
    with pytest.raises(AttributeError, match="unknown_field"):
        set_attribute(origin, "unknown_field", True)
    assert origin.properties is properties
    foreign = Operation(ops.I_Select, origin.block, ops.SelectProperties())
    with pytest.raises(TypeError, match="kind"):
        ops.generic_properties(ops.I_DbgRecord, {}, foreign)
    with pytest.raises(TypeError, match="source"):
        ops.generic_properties(ops.I_DbgRecord, {"kind": "dbg_value", "source": origin})
    assert ops.generic_properties(ops.I_Select, {}, origin) == ops.SelectProperties()


def test_missing_debug_record_kind_is_a_parse_error() -> None:
    with pytest.raises(ParseError, match="kind"):
        parse_mir_fragment(StringIO("func @f {\n^entry:\n  g.dbg_record\n}\n"))


@pytest.mark.parametrize("kind", ['""', "0", "null"])
def test_verifier_checks_debug_record_kind(kind: str) -> None:
    (function,) = parse_mir_fragment(
        StringIO(f"""func @bad {{
  ^entry(%s:state):
    g.dbg_record [kind={kind}]
    g.return
    > ^exit %s
  ^exit(%s1:state):
}}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert any(
        "Debug record kind must be a nonempty string" in e for e in context.errors
    )


def test_unhandled_opcode_cannot_create_a_fallback_property_dictionary() -> None:
    opcode = OperationName("custom", namespace="generic")
    with pytest.raises(TypeError, match="No property schema for custom"):
        ops.generic_properties(opcode, {"kind": "dbg_value"})


@pytest.mark.parametrize("part", ["argument", "block", "instruction"])
def test_payload_verifier_still_rejects_llvm_function_parts(part: str) -> None:
    module = parse(StringIO("define i32 @source(i32 %x) { ret i32 %x }"))
    assert module is not None
    source = module.functions[0]
    payload = {
        "argument": source.arguments[0],
        "block": source.basic_blocks[0],
        "instruction": source.basic_blocks[0].instructions[0],
    }[part]
    (function,) = parse_mir_fragment(
        StringIO("""func @bad {
  ^entry(%s:state):
    %x:llvm<i32> = g.iconst [0]
    g.return
    > ^exit %s, %x
  ^exit(%s1:state, %v:llvm<i32>):
}
""")
    )
    operation = function.entry().operations[0]
    operation.name = ops.I_Constant
    operation.properties = ops.LLVMSourceProperties(payload)
    context = MIVerifyContext()
    check_function(context, function)
    assert any("MIR refers to part of an LLVM function" in e for e in context.errors)


def test_declared_schema_supplies_constructor_without_a_factory_entry() -> None:
    opcode = MIOperationName(
        "custom_debug", None, ops.DbgRecordProperties, [], namespace="generic"
    )
    properties = ops.generic_properties(opcode, {"kind": "dbg_custom"})
    assert properties == ops.DbgRecordProperties("dbg_custom")
    assert opcode.properties_type is type(properties)
    with pytest.raises(TypeError, match="unknown_field"):
        ops.generic_properties(opcode, {"kind": "dbg_custom", "unknown_field": True})


def test_x86_preparation_records_preserve_symbol_references_and_hints() -> None:
    offset = ops.generic_properties(
        xg.I_TLSOffset,
        {
            "symbol": "variable",
            "model": ThreadLocalMode.INITIAL_EXEC,
        },
    )
    assert isinstance(offset, xg.TLSOffsetProperties)
    assert offset.model is ThreadLocalMode.INITIAL_EXEC
    assert list(offset.symbol_references(xg.I_TLSOffset)) == ["variable"]
    source = Operation(xg.I_TLSOffset, Block(), offset)
    cloned = ops.generic_properties(xg.I_TLSOffset, {}, source)
    assert cloned == offset and cloned is not offset
    symbol = ops.generic_properties(xg.I_TLSAddress, {"symbol": "variable"}, source)
    assert isinstance(symbol, xg.TLSSymbolProperties)
    assert not hasattr(symbol, "model")
    assert list(symbol.symbol_references(xg.I_TLSAddress)) == ["variable"]
    pointer = ops.generic_properties(xg.I_ThreadPointer, {"segment": True})
    assert pointer == xg.ThreadPointerProperties(True)
    empty = ops.generic_properties(xg.I_FloatNeg, {}, source)
    assert type(empty) is MIOperationProperties
    for opcode in (xg.I_FloatNeg, xg.I_TLSOffset, xg.I_TLSAddress, xg.I_ThreadPointer):
        assert opcode.asmstring is None and not opcode.has_trait(MI_OPERATION)
