"""Atomic accesses and gathers retain typed memory attributes without origins."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.gather import form_gather
from isel.rewrite import set_attribute
from llvm_ir.instructions import ATOMIC_RMW_OPERATIONS, AtomicOrdering
from llvm_ir.types import VectorType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.parse import ParseError
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.print import print_context

MONOTONIC = AtomicOrdering.MONOTONIC
SEQ_CST = AtomicOrdering.SEQUENTIALLY_CONSISTENT


def _transfer() -> MIFunction:
    module = parse(
        StringIO("""
      define i32 @access(ptr %p, i32 %x) {
        %pair = cmpxchg weak volatile ptr %p, i32 0, i32 %x
            syncscope("singlethread") acq_rel acquire, align 8
        %old = atomicrmw volatile add ptr %p, i32 %x
            syncscope("singlethread") acq_rel, align 8
        fence syncscope("singlethread") seq_cst
        ret i32 %old
      }
    """)
    )
    assert module is not None
    return transfer_to_mir(module.functions[0])


def _op(function: MIFunction, opcode: MIOperationName) -> Operation:
    return next(op for block in function for op in block if op.name is opcode)


def _roundtrip(function: MIFunction) -> MIFunction:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    out = StringIO()
    print_function(print_context(out), function)
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    again = StringIO()
    print_function(print_context(again), restored)
    assert out.getvalue() == again.getvalue()
    return restored


def test_atomic_transfer_preserves_enums_and_access_fields() -> None:
    function = _transfer()
    for _ in range(2):
        cas = _op(function, ops.I_AtomicCmpXchg).props(ops.AtomicCmpXchgProperties)
        assert replace(cas) == ops.AtomicCmpXchgProperties(
            AtomicOrdering.ACQUIRE_RELEASE,
            AtomicOrdering.ACQUIRE,
            weak=True,
            volatile=True,
            sync_scope=b"singlethread",
            align=8,
        )
        rmw = _op(function, ops.I_AtomicRMW).props(ops.AtomicRMWProperties)
        assert replace(rmw) == ops.AtomicRMWProperties(
            "add",
            AtomicOrdering.ACQUIRE_RELEASE,
            volatile=True,
            sync_scope=b"singlethread",
            align=8,
        )
        fence = _op(function, ops.I_Fence).props(ops.FenceProperties)
        assert replace(fence) == ops.FenceProperties(SEQ_CST, b"singlethread")
        assert cas.success_ordering is AtomicOrdering.ACQUIRE_RELEASE
        assert cas.failure_ordering is AtomicOrdering.ACQUIRE
        for properties in (cas, rmw, fence):
            assert not hasattr(properties, "source") and not hasattr(
                properties, "attributes"
            )
        function = _roundtrip(function)


def test_gather_formation_has_only_address_attributes() -> None:
    path = Path(__file__).parents[1] / "x86" / "vector" / "gather.ll"
    with path.open() as stream:
        module = parse(stream)
    assert module is not None
    source = next(f for f in module.functions if f.name == "lookup")
    function = transfer_to_mir(source)
    call = _op(function, ops.I_BuiltinCall)
    pointers, alignment, mask, passthru = g.call_arguments(call)
    assert g.int_constant(alignment) == 4
    typ = g.value_type(call.results[0])
    assert isinstance(typ, VectorType)
    form_gather(call, function.data_layout, pointers, 4, mask, passthru, typ)
    for _ in range(2):
        gather = _op(function, ops.I_Gather)
        assert replace(gather.props(ops.GatherProperties)) == ops.GatherProperties(
            4, align=4
        )
        assert g.attr(gather, "scale") == 4 and g.attr(gather, "align") == 4
        assert g.attr(gather, "callee_name") is None
        assert not hasattr(gather.properties, "source")
        function = _roundtrip(function)


@pytest.mark.parametrize(
    "opcode,properties",
    [
        (ops.I_Gather, ops.GatherProperties(8, align=8)),
        (
            ops.I_AtomicCmpXchg,
            ops.AtomicCmpXchgProperties(SEQ_CST, MONOTONIC, weak=True),
        ),
        (ops.I_AtomicRMW, ops.AtomicRMWProperties("xor", SEQ_CST, elementwise=True)),
        (ops.I_Fence, ops.FenceProperties(SEQ_CST, b"singlethread")),
    ],
)
def test_builders_copy_records_without_accepting_other_fields(
    opcode: MIOperationName, properties: MIOperationProperties
) -> None:
    anchor = Operation(opcode, Block(), properties)
    copied = ops.generic_properties(opcode, {}, anchor)
    assert copied == properties and copied is not properties
    with pytest.raises(TypeError, match="function_type"):
        ops.generic_properties(opcode, {"function_type": 0}, anchor)
    with pytest.raises(AttributeError, match="callee_name"):
        set_attribute(anchor, "callee_name", "llvm.example")
    assert ops.generic_properties(ops.I_Load, {}, anchor) == ops.LoadProperties()
    assert ops.generic_properties(ops.I_Freeze, {}, anchor) == MIOperationProperties()
    # Sharing common atomic fields does not transfer another opcode's meaning.
    foreign = Operation(
        ops.I_DbgRecord, anchor.block, ops.GenericAttributes(source=properties)
    )
    assert g.attr(foreign, "sync_scope") is None
    assert g.attr(foreign, "weak") is None
    assert g.attr(foreign, "operation") is None
    assert g.attr(foreign, "scale") is None


@pytest.mark.parametrize("operation", sorted(ATOMIC_RMW_OPERATIONS))
def test_rmw_names_use_the_frontend_table(operation: str) -> None:
    function = _transfer()
    _op(function, ops.I_AtomicRMW).props(ops.AtomicRMWProperties).operation = operation
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors


@pytest.mark.parametrize(
    "opcode,field,value,message",
    [
        (ops.I_AtomicCmpXchg, "success_ordering", "seq_cst", "LLVM AtomicOrdering"),
        (ops.I_AtomicCmpXchg, "failure_ordering", None, "LLVM AtomicOrdering"),
        (ops.I_AtomicCmpXchg, "weak", 1, "weak marker"),
        (ops.I_AtomicCmpXchg, "align", -1, "alignment"),
        (ops.I_AtomicRMW, "operation", "unknown", "LLVM atomicrmw name"),
        (ops.I_AtomicRMW, "ordering", None, "LLVM AtomicOrdering"),
        (ops.I_AtomicRMW, "elementwise", 1, "elementwise marker"),
        (ops.I_AtomicRMW, "volatile", 1, "volatility"),
        (ops.I_AtomicRMW, "sync_scope", "singlethread", "scope must be bytes"),
        (ops.I_Fence, "ordering", "seq_cst", "LLVM AtomicOrdering"),
        (ops.I_Fence, "sync_scope", "singlethread", "scope must be bytes"),
    ],
)
def test_verifier_checks_atomic_property_values(
    opcode: MIOperationName, field: str, value: object, message: str
) -> None:
    function = _transfer()
    set_attribute(_op(function, opcode), field, value)
    context = MIVerifyContext()
    check_function(context, function)
    assert any(message in error for error in context.errors), context.errors


@pytest.mark.parametrize(
    "fields,message",
    [("scale=3", "scale"), ("scale=true", "scale"), ("scale=1, align=-1", "alignment")],
)
def test_verifier_checks_gather_address_fields(fields: str, message: str) -> None:
    arguments = (
        "%s:state, %p:llvm<ptr>, %i:llvm<<4 x i32>>, "
        "%mask:llvm<<4 x i1>>, %pass:llvm<<4 x i32>>"
    )
    (function,) = parse_mir_fragment(
        StringIO(f"""func @bad {{
  ^entry({arguments}):
    %v:llvm<<4 x i32>>, %next:state = g.gather [{fields}] %p, %i, %mask, %pass, %s
    g.return
    > ^exit %next
  ^exit(%out:state):
}}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert any(message in error for error in context.errors), context.errors


@pytest.mark.parametrize(
    "opcode,fields,missing",
    [
        ("gather", "", "scale"),
        (
            "atomic_cmp_xchg",
            "success_ordering=$g.ordering.monotonic",
            "failure_ordering",
        ),
        ("atomic_rmw", 'operation="add"', "ordering"),
        ("fence", "", "ordering"),
    ],
)
def test_parser_requires_address_and_ordering_information(
    opcode: str, fields: str, missing: str
) -> None:
    attributes = f" [{fields}]" if fields else ""
    with pytest.raises(ParseError, match=missing):
        parse_mir_fragment(
            StringIO(f"""func @missing {{
  ^entry:
    g.{opcode}{attributes}
}}
""")
        )
