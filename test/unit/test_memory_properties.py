"""Typed memory access properties survive transfer, rewriting and MIR text."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from pathlib import Path
from typing import assert_type

import pytest

from ir.ir import Block, Operation
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.extensions import ExtensionKind
from isel.generic_build import build
from isel.generic_ops import (
    LLVMValueType,
    LoadProperties,
    MemoryAccessProperties,
    StoreProperties,
    piece_properties,
)
from isel.generic_simplify import simplify, simplify_context
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import input_state, state_result, type_state
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.isel._isel_dynamic_stack import lower_dynamic_allocas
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


def test_extending_load_requires_a_single_extension_kind() -> None:
    function = _transfer("""
      define i32 @access(ptr %p) {
        %loaded = load i32, ptr %p
        ret i32 %loaded
      }
    """)
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    props = load.props(LoadProperties)
    load.properties = replace(props, memory_bits=8, extension=ExtensionKind.BOTH)
    context = MIVerifyContext()
    check_function(context, function)
    assert any(
        "Load extension must be sign or zero" in error for error in context.errors
    )


@pytest.mark.parametrize(
    ("variant", "errors"),
    [
        ("valid", ()),
        ("missing", ("state operand", "state result")),
        ("first", ("state operand",)),
        ("wrong_type", ("state operand",)),
        ("duplicate", ("state operand", "state result")),
    ],
)
def test_store_state_layout(variant: str, errors: tuple[str, ...]) -> None:
    path = Path(__file__).resolve().parents[1] / "x86/isel/isel_store.mi"
    with path.open() as source:
        function, *_ = parse_mir_fragment(source)
    old = function.entry().operations[0]
    assert old.name is ops.I_Store
    value, pointer = g.data_inputs(old)
    state = input_state(old)
    operands = {
        "valid": (value, pointer, state),
        "missing": (value, pointer),
        "first": (state, value, pointer),
        "wrong_type": (value, pointer, value),
        "duplicate": (value, pointer, state, state),
    }[variant]
    store = build(old.block, ops.I_Store, operands, StoreProperties(volatile=True))
    outgoing = state if variant == "missing" else store.add_result(type_state)
    if variant == "duplicate":
        store.add_result(type_state)
    replace_uses_with(state_result(old), outgoing)
    invalidate_operation(old)
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == len(errors)
    for expected, error in zip(errors, context.errors, strict=True):
        assert expected in error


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
    copied = build(
        block,
        ops.I_Load,
        (pointer,),
        piece_properties(ops.I_Load, anchor),
    )
    copied.add_result(LLVMValueType(IntegerType(32)))
    assert (
        copied.props(LoadProperties) == properties
        and copied.properties is not properties
    )
    # Without a source nothing is taken from an operation of the same opcode.
    plain = build(anchor.block, ops.I_Load, (pointer,), LoadProperties())
    plain.add_result(LLVMValueType(IntegerType(32)))
    assert plain.props(LoadProperties) == LoadProperties()
    stored = ops.piece_properties(ops.I_Store, anchor)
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


def test_alloca_required_type_and_roundtrip() -> None:
    function = _transfer("""
      declare void @consume(ptr)
      define void @allocation(i32 %count) {
        %slot = alloca i32, i32 %count, align 32
        call void @consume(ptr %slot)
        ret void
      }
    """)
    (allocation,) = [
        op for block in function for op in block if op.name is ops.I_Alloca
    ]
    properties = allocation.props(ops.AllocaProperties)
    assert_type(properties.allocated_type, LLVMType)
    assert properties.allocated_type == IntegerType(32)
    assert properties.align == 32
    assert not properties.inalloca and not properties.swifterror
    assert not properties.dynamic_size_lowered
    assert not hasattr(properties, "source") and not hasattr(properties, "attributes")
    restored = _roundtrip(function)
    (restored_alloca,) = [
        op for block in restored for op in block if op.name is ops.I_Alloca
    ]
    assert replace(restored_alloca.props(ops.AllocaProperties)) == properties
    copied = ops.piece_properties(ops.I_Alloca, allocation, align=64)
    assert isinstance(copied, ops.AllocaProperties)
    assert copied.align == 64 and properties.align == 32
    assert copied.allocated_type is properties.allocated_type


def test_dynamic_alloca_copies_typed_lowering_state() -> None:
    function = _transfer("""
      declare void @consume(ptr)
      define void @allocation(i32 %count) {
        %slot = alloca i32, i32 %count, align 4
        call void @consume(ptr %slot)
        ret void
      }
    """)
    (allocation,) = [
        op for block in function for op in block if op.name is ops.I_Alloca
    ]
    original = allocation.props(ops.AllocaProperties)
    assert lower_dynamic_allocas(function)
    lowered = allocation.props(ops.AllocaProperties)
    assert lowered is not original
    assert lowered.allocated_type == IntegerType(8) and lowered.align == 16
    assert lowered.dynamic_size_lowered
    assert original.allocated_type == IntegerType(32) and original.align == 4
    assert not original.dynamic_size_lowered
    assert not lower_dynamic_allocas(function)
    restored = _roundtrip(function)
    (allocation,) = [
        op for block in restored for op in block if op.name is ops.I_Alloca
    ]
    assert replace(allocation.props(ops.AllocaProperties)) == lowered


@pytest.mark.parametrize("fields", ["", "allocated_type=0"])
def test_alloca_parser_requires_llvm_type(fields: str) -> None:
    with pytest.raises(ParseError, match="requires an LLVM allocated_type"):
        parse_mir_fragment(
            StringIO(f"""func @bad {{
  ^entry(%count:llvm<i32>):
    %slot:llvm<ptr> = g.alloca [{fields}] %count
}}
""")
        )


def test_alloca_promises_are_retained_in_typed_fields() -> None:
    properties = ops.AllocaProperties(IntegerType(8), inalloca=True, swifterror=True)
    (function,) = parse_mir_fragment(
        StringIO("""func @promises {
  ^entry(%n:llvm<i32>):
    %s:llvm<ptr> = g.alloca [allocated_type=llvm<i8>, inalloca=true, swifterror=true] %n
}
""")
    )
    assert (
        replace(function.entry().operations[0].props(ops.AllocaProperties))
        == properties
    )
    assert (
        replace(_roundtrip(function).entry().operations[0].props(ops.AllocaProperties))
        == properties
    )


@pytest.mark.parametrize(
    "promises", ["", "inbounds", "nusw", "nuw", "nusw nuw", "inbounds nuw"]
)
@pytest.mark.parametrize("vector", [False, True])
def test_gep_required_type_flags_and_view(promises: str, vector: bool) -> None:
    pointer = "<2 x ptr>" if vector else "ptr"
    index = "<2 x i64>" if vector else "i64"
    function = _transfer(f"""
      define {pointer} @address({pointer} %base, {index} %index) {{
        %result = getelementptr {promises} i32, {pointer} %base, {index} %index
        ret {pointer} %result
      }}
    """)
    (gep,) = [
        op for block in function for op in block if op.name is ops.I_GetElementPtr
    ]
    properties = gep.props(ops.GetElementPtrProperties)
    assert_type(properties.source_element_type, LLVMType)
    assert properties.source_element_type == IntegerType(32)
    flags = promises.split()
    assert properties.inbounds == ("inbounds" in flags)
    assert properties.nusw == ("nusw" in flags)
    assert properties.nuw == ("nuw" in flags)
    assert not hasattr(properties, "source") and not hasattr(properties, "attributes")
    view = g.gep_of(gep)
    assert view.source_element_type is properties.source_element_type
    assert view.inbounds == properties.inbounds
    assert view.nusw == properties.nusw and view.nuw == properties.nuw
    restored = _roundtrip(function)
    (gep,) = [
        op for block in restored for op in block if op.name is ops.I_GetElementPtr
    ]
    assert replace(gep.props(ops.GetElementPtrProperties)) == properties
    copied = ops.piece_properties(ops.I_GetElementPtr, gep, nuw=True)
    assert isinstance(copied, ops.GetElementPtrProperties)
    assert copied is not properties and copied.nuw


@pytest.mark.parametrize("fields", ["", "source_element_type=0"])
def test_gep_parser_requires_llvm_source_type(fields: str) -> None:
    with pytest.raises(ParseError, match="requires an LLVM source_element_type"):
        parse_mir_fragment(
            StringIO(f"""func @bad {{
  ^entry(%base:llvm<ptr>, %index:llvm<i64>):
    %result:llvm<ptr> = g.gep [{fields}] %base, %index
}}
""")
        )


def test_gep_promises_are_boolean() -> None:
    (function,) = parse_mir_fragment(
        StringIO("""func @bad {
  ^entry(%s:state, %p:llvm<ptr>, %i:llvm<i64>):
    %r:llvm<ptr> = g.gep [source_element_type=llvm<i8>, inbounds=1] %p, %i
    g.return
    > ^exit %s, %r
  ^exit(%end:state, %result:llvm<ptr>):
}
""")
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert len(context.errors) == 1
    assert "GEP wrap promises must be boolean" in context.errors[0]


def test_gep_byte_offset_simplification_reads_typed_properties() -> None:
    function = _transfer("""
      define i64 @address(ptr %p, i64 %x) {
        %base = ptrtoaddr ptr %p to i64
        %offset = sub i64 %x, %base
        %pointer = getelementptr i8, ptr %p, i64 %offset
        %result = ptrtoaddr ptr %pointer to i64
        ret i64 %result
      }
    """)
    casts = [op for block in function for op in block if op.name is ops.I_PtrToAddr]
    operation = casts[-1]
    typ = operation.results[0].type
    assert isinstance(typ, ops.LLVMValueType)
    result = simplify(
        simplify_context(function),
        operation.name,
        g.data_inputs(operation),
        typ,
        operation,
    )
    assert result is function.entry().arguments[2]
