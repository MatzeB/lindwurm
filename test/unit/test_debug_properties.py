"""Debug records complete the typed generic property schemas."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation, OperationName
from isel import generic_ops as ops
from isel.debug_records import function_debug
from llvm_ir.instructions import DbgRecord
from llvm_ir.thread_local import ThreadLocalMode
from llvm_parse.parser import parse
from mir.mioperation import MI_OPERATION, MIOperationName, MIOperationProperties
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86 import generic_ops as xg


def test_debug_records_name_variables_and_transfer_to_no_operation() -> None:
    """Records must not change code (doc/debug_info.md): the transfer keeps
    the subprogram and the variables they name on the function, and makes
    no operation whose operands would count as uses."""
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
    assert len(records) == 6
    function = transfer_to_mir(llvm_function)
    assert not [
        op
        for block in function
        for op in block
        if op.name in (ops.I_DbgRecord, ops.I_MetadataAsValue)
    ]
    assert function.debug is not None
    assert function.debug.subprogram is module.metadata_nodes[6]
    assert function.debug.variables == (module.metadata_nodes[1],)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors


def test_debug_record_builders_require_kind_and_copy_records() -> None:
    properties = ops.DbgRecordProperties("dbg_value")
    origin = Operation(ops.I_DbgRecord, Block(), properties)
    copied = ops.piece_properties(ops.I_DbgRecord, origin)
    assert copied == properties and copied is not properties
    changed = ops.piece_properties(ops.I_DbgRecord, origin, kind="dbg_assign")
    assert changed == replace(properties, kind="dbg_assign")
    origin.props(ops.DbgRecordProperties).kind = "dbg_label"
    assert properties.kind == "dbg_label"
    with pytest.raises(AttributeError, match="unknown_field"):
        origin.properties.unknown_field = True  # ty: ignore[unresolved-attribute]
    assert origin.properties is properties
    foreign = Operation(ops.I_Select, origin.block, ops.SelectProperties())
    with pytest.raises(TypeError, match="kind"):
        ops.piece_properties(ops.I_DbgRecord, foreign)
    with pytest.raises(TypeError, match="source"):
        ops.generic_properties(ops.I_DbgRecord, {"kind": "dbg_value", "source": origin})
    assert ops.piece_properties(ops.I_Select, origin) == ops.SelectProperties()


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
    cloned = ops.piece_properties(xg.I_TLSOffset, source)
    assert cloned == offset and cloned is not offset
    symbol = ops.piece_properties(xg.I_TLSAddress, source, symbol="variable")
    assert isinstance(symbol, xg.TLSSymbolProperties)
    assert not hasattr(symbol, "model")
    assert list(symbol.symbol_references(xg.I_TLSAddress)) == ["variable"]
    pointer = ops.generic_properties(xg.I_ThreadPointer, {"segment": True})
    assert pointer == xg.ThreadPointerProperties(True)
    empty = ops.piece_properties(xg.I_FloatNeg, source)
    assert type(empty) is MIOperationProperties
    for opcode in (xg.I_FloatNeg, xg.I_TLSOffset, xg.I_TLSAddress, xg.I_ThreadPointer):
        assert opcode.asmstring is None and not opcode.has_trait(MI_OPERATION)


_INLINED_AND_CALLED = """\
define void @caller() !dbg !4 {
  call void @callee(), !dbg !9
  ret void, !dbg !10
}

declare !dbg !11 void @callee()

!llvm.dbg.cu = !{!0}
!llvm.module.flags = !{!2}

!0 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !1, \
emissionKind: FullDebug)
!1 = !DIFile(filename: "a.cpp", directory: "/src")
!2 = !{i32 2, !"Debug Info Version", i32 3}
!3 = !DISubroutineType(types: !{null})
!4 = distinct !DISubprogram(name: "caller", scope: !1, file: !1, line: 1, \
type: !3, flags: DIFlagAllCallsDescribed, spFlags: DISPFlagDefinition, \
unit: !0)
!5 = distinct !DISubprogram(name: "helper", scope: !1, file: !1, line: 2, \
type: !3, spFlags: DISPFlagDefinition, unit: !0)
!6 = distinct !DILexicalBlock(scope: !5, file: !1, line: 3)
!7 = distinct !DILocation(line: 5, scope: !4)
!9 = !DILocation(line: 4, scope: !6, inlinedAt: !7)
!10 = !DILocation(line: 6, scope: !4)
!11 = !DISubprogram(name: "callee", scope: !1, file: !1, line: 7, type: !3, \
spFlags: 0)
"""


def test_function_debug_names_inlined_and_called_subprograms() -> None:
    """A declaration's `!dbg` comes before its node, and the parser fills
    it in; the code of `helper` inlined from a lexical block names it."""
    module = parse(StringIO(_INLINED_AND_CALLED))
    assert module is not None
    caller = next(f for f in module.functions if f.name == "caller")
    debug = function_debug(caller)
    assert debug is not None
    assert debug.inlined == (module.metadata_nodes[5],)
    assert debug.called == (module.metadata_nodes[11],)
