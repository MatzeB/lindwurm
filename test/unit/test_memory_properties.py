"""Typed memory access properties survive transfer, rewriting and MIR text."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from typing import assert_type

import pytest

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel.generic_ops import LoadProperties, MemoryAccessProperties, StoreProperties
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.rewrite import emit_before
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import IntegerType, PointerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.parse import ParseError
from mir.print import print_function
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.print import print_context


def _transfer(source: str) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    return transfer_to_mir(next(f for f in module.functions if f.basic_blocks))


def _roundtrip(function: MIFunction) -> MIFunction:
    out = StringIO()
    print_function(print_context(out), function)
    (restored,) = parse_mir_fragment(StringIO(out.getvalue()))
    again = StringIO()
    print_function(print_context(again), restored)
    assert out.getvalue() == again.getvalue()
    return restored


@pytest.mark.parametrize("atomic", [False, True])
@pytest.mark.parametrize("volatile", [False, True])
def test_load_store_transfer_and_enum_identity(atomic: bool, volatile: bool) -> None:
    prefix = ("atomic " if atomic else "") + ("volatile " if volatile else "")
    load_order = 'syncscope("singlethread") acquire' if atomic else ""
    store_order = 'syncscope("singlethread") release' if atomic else ""
    function = _transfer(f"""
      define i32 @access(ptr %p, i32 %value) {{
        %loaded = load {prefix}i32, ptr %p {load_order}, align 4
        store {prefix}i32 %value, ptr %p {store_order}, align 4
        ret i32 %loaded
      }}
    """)
    load, store = function.entry().operations[:2]
    read = load.props(LoadProperties)
    write = store.props(StoreProperties)
    assert_type(read.ordering, AtomicOrdering | None)
    assert isinstance(read, MemoryAccessProperties) and isinstance(
        write, MemoryAccessProperties
    )
    assert read.align == write.align == 4
    assert read.volatile is write.volatile is volatile
    assert read.ordering is (AtomicOrdering.ACQUIRE if atomic else None)
    assert write.ordering is (AtomicOrdering.RELEASE if atomic else None)
    assert read.sync_scope == write.sync_scope == (b"singlethread" if atomic else None)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    restored = _roundtrip(function)
    for original, parsed in zip(
        function.entry().operations[:2], restored.entry().operations[:2], strict=True
    ):
        assert replace(parsed.props(MemoryAccessProperties)) == original.properties
    assert not hasattr(write, "nonnull") and not hasattr(write, "range")
    assert not hasattr(read, "source") and not hasattr(read, "attributes")


def test_load_value_facts_are_materialized() -> None:
    function = _transfer("""
      define i32 @facts(ptr %p) {
        %value = load i32, ptr %p, align 4, !range !0
        ret i32 %value
      }
      !0 = !{i32 0, i32 17}
    """)
    properties = function.entry().operations[0].props(LoadProperties)
    assert properties.range == (0, 17)
    restored = _roundtrip(function)
    assert replace(restored.entry().operations[0].props(LoadProperties)) == properties


def test_access_width_legalization_is_independent_and_idempotent() -> None:
    function = _transfer("""
      define i12 @narrow(ptr %p, i12 %value) {
        %loaded = load i12, ptr %p, align 2
        store i12 %value, ptr %p, align 2
        ret i12 %loaded
      }
    """)
    load, store = function.entry().operations[:2]
    original = [op.props(MemoryAccessProperties) for op in (load, store)]
    legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    assert legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    for op, old in zip((load, store), original, strict=True):
        properties = op.props(MemoryAccessProperties)
        assert properties is not old and old.memory_bits is None
        assert properties.memory_bits == 16 and properties.align == 2
    assert not legalize_scalar_operations(function, X86_SCALAR_LEGALIZATION)
    restored = _roundtrip(function)
    reads = [op for block in restored for op in block if op.name is ops.I_Load]
    writes = [op for block in restored for op in block if op.name is ops.I_Store]
    assert reads[0].props(LoadProperties).memory_bits == 16
    assert writes[0].props(StoreProperties).memory_bits == 16


def test_builder_copy_and_store_field_isolation() -> None:
    block = Block()
    pointer = block.add_argument(ops.LLVMValueType(PointerType(0)))
    properties = LoadProperties(align=8, nonnull=True, range=(0, 17))
    anchor = Operation(ops.I_Load, block, properties)
    anchor.add_operand(pointer)
    value = anchor.add_result(ops.LLVMValueType(IntegerType(32)))
    block.operations.append(anchor)
    copied = emit_before(anchor, ops.I_Load, IntegerType(32), (pointer,))
    assert (
        copied.props(LoadProperties) == properties
        and copied.properties is not properties
    )
    stored = ops.generic_properties(ops.I_Store, {}, anchor)
    assert stored == StoreProperties()
    with pytest.raises(TypeError, match="nonnull"):
        ops.generic_properties(ops.I_Store, {"nonnull": True})
    assert value.owner is anchor


def test_verifier_requires_atomic_ordering_enum() -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @bad {
  ^entry(%s:state, %p:llvm<ptr>):
    %value:llvm<i32>, %s1:state = g.load [ordering=0] %p, %s
    g.return
    > ^exit %s1, %value
  ^exit(%end:state, %result:llvm<i32>):
}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "LLVM AtomicOrdering" in context.errors[0]


def test_store_parser_rejects_load_only_facts() -> None:
    with pytest.raises(ParseError, match="nonnull"):
        parse_mir_fragment(
            StringIO("""func @bad {
  ^entry(%s:state, %p:llvm<ptr>, %value:llvm<i32>):
    %s1:state = g.store [nonnull=true] %value, %p, %s
}
""")
        )
