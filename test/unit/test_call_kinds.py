"""Call kinds expose special callees as properties and retain SSA arguments."""

from __future__ import annotations

from dataclasses import fields
from io import StringIO
from pathlib import Path

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.alloca_lifetime import _events, _noncapturing
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, function_of
from isel.generic_ops import (
    BuiltinCallProperties,
    CallProperties,
    InlineAsmCallProperties,
)
from isel.simplify.constant_range import ConstantRange, annotated_range
from isel.simplify.context import SimplifyContext
from isel.simplify.value_tracking import is_known_nonzero, is_noalias_call
from isel.wide_integers import lower_wide_integers
from llvm_ir.function import Function
from llvm_ir.instructions import FLAG_NNAN, CallBase, TailCallKind
from llvm_ir.types import FunctionType, IntegerType
from llvm_parse.parser import parse
from mir.mioperation import MIOperationName
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_file
from passes.driver import cg_function
from test.mir.fixtures import parse_mir_fragment, transfer_to_mir
from x86.driver import context as x86_context
from x86.parse import parse_mir
from x86.print import print_context

SOURCE = (Path(__file__).parents[1] / "x86/calls/call_kinds.ll").read_text()


def test_call_kinds_properties_and_roundtrip() -> None:
    source = parse(StringIO(SOURCE))
    assert source is not None
    function = transfer_to_mir(source.functions[-1])
    calls = [
        op
        for block in function
        for op in block
        if isinstance(op.properties, CallProperties)
    ]
    assert [op.name for op in calls] == [
        ops.I_Call,
        ops.I_Call,
        ops.I_BuiltinCall,
        ops.I_InlineAsmCall,
    ]
    direct, indirect, builtin, assembly = calls
    for call in calls:
        assert isinstance(call.properties, CallProperties)
        assert not hasattr(call.properties, "source")
        assert not hasattr(call.properties, "kind")
        assert isinstance(call.name, MIOperationName)
        assert call.name.properties_type is type(call.properties)
        assert call.properties.num_arguments == len(g.call_arguments(call))
    direct_target = g.payload(direct.operands[0].value)
    assert isinstance(direct_target, Function) and direct_target.name == "ordinary"
    assert not isinstance(g.payload(indirect.operands[0].value), Function)
    assert isinstance(builtin.properties, BuiltinCallProperties)
    assert builtin.properties.callee_name == "llvm.bswap.i32"
    assert isinstance(assembly.properties, InlineAsmCallProperties)
    assert assembly.properties.asm_string == b""
    assert assembly.properties.constraints == b"=r,0"
    assert assembly.properties.side_effects
    assert g.call_arguments(builtin) == [g.result_value(indirect)]
    assert builtin.operands[0].value is g.result_value(indirect)
    assert g.call_arguments(assembly) == [g.result_value(builtin)]
    assert assembly.operands[0].value is g.result_value(builtin)
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors
    assert function.module is not None
    output = StringIO()
    print_file(print_context(output), function.module)
    reparsed = parse_mir(StringIO(output.getvalue()))
    repeated = StringIO()
    print_file(print_context(repeated), reparsed)
    assert repeated.getvalue() == output.getvalue()


def test_builtin_bundle_offsets_are_arguments_relative() -> None:
    source = parse(
        StringIO("""
        declare void @llvm.assume(i1)
        define void @f(i1 %condition, ptr %p) {
          call void @llvm.assume(i1 %condition) [ "nonnull"(ptr %p) ]
          ret void
        }
    """)
    )
    assert source is not None
    instruction = source.functions[-1].basic_blocks[0].instructions[0]
    assert isinstance(instruction, CallBase)
    original = tuple((b.start, b.end) for b in instruction.bundles)
    function = transfer_to_mir(source.functions[-1])
    call = next(
        op for block in function for op in block if op.name is ops.I_BuiltinCall
    )
    (bundle,) = call.props(ops.CallProperties).bundles
    assert (bundle.start, bundle.end) == (original[0][0] - 1, original[0][1] - 1)
    assert tuple((b.start, b.end) for b in instruction.bundles) == original
    assert call.operands[bundle.start].value is function.entry().arguments[2]


def test_branch_call_kinds_keep_cfg_edges() -> None:
    source = parse(
        StringIO("""
        declare void @llvm.amdgcn.kill(i1)
        define void @builtin(i1 %condition) {
          callbr void @llvm.amdgcn.kill(i1 %condition) to label %cont [label %killed]
        cont:
          ret void
        killed:
          unreachable
        }
        define void @assembly(i32 %x) {
          callbr void asm sideeffect "", "r,!i"(i32 %x) to label %cont [label %other]
        cont:
          ret void
        other:
          ret void
        }
    """)
    )
    assert source is not None
    for definition, kind in zip(
        source.functions[-2:], (ops.I_BuiltinCallBr, ops.I_InlineAsmCallBr), strict=True
    ):
        function = transfer_to_mir(definition)
        call = function.entry().terminator()
        assert call.name is kind
        assert len(function.entry().outs) == 2
        assert len(g.call_arguments(call)) == 1
        verify = MIVerifyContext()
        check_function(verify, function)
        assert not verify.errors
        if kind is ops.I_InlineAsmCallBr:
            # Selected as INLINEASM_BR (test/x86/isel/asm_goto.ll).
            cg_function(x86_context(StringIO(), {}), definition, 0)
            continue
        message = r"Unsupported intrinsic branch call llvm\.amdgcn\.kill"
        with pytest.raises(NotImplementedError, match=message):
            cg_function(x86_context(StringIO(), {}), definition, 0)


def test_builtin_declaration_metadata_survives_without_module_data() -> None:
    source = parse(
        StringIO("""
        declare range(i8 0, 9) i8 @llvm.ctpop.i8(i8)
        define i8 @f(i8 %x) {
          %r = call i8 @llvm.ctpop.i8(i8 %x)
          ret i8 %r
        }
    """)
    )
    assert source is not None
    function = transfer_to_mir(source.functions[-1])
    assert function.module is not None and function.module.data is None
    output = StringIO()
    print_file(print_context(output), function.module)
    function = parse_mir(StringIO(output.getvalue())).functions[0]
    call = next(
        op for block in function for op in block if op.name is ops.I_BuiltinCall
    )
    ctx = SimplifyContext(function.data_layout, True, {})
    assert annotated_range(ctx, g.result_value(call)) == ConstantRange.non_empty(
        8, 0, 9
    )


def test_wide_builtin_diagnostic_needs_no_declaration() -> None:
    source = parse(
        StringIO("""
        declare i256 @llvm.bswap.i256(i256)
        define i256 @f(i256 %x) {
          %r = call i256 @llvm.bswap.i256(i256 %x)
          ret i256 %r
        }
    """)
    )
    assert source is not None
    function = transfer_to_mir(source.functions[-1])
    assert function.module is not None and function.module.data is None
    with pytest.raises(ValueError, match=r"Unsupported intrinsic @llvm\.bswap\.i256"):
        lower_wide_integers(function)


def test_builder_can_reuse_a_callee_value() -> None:
    source = parse(
        StringIO("""
        declare i32 @llvm.bswap.i32(i32)
        define i32 @f(i32 %x) { ret i32 %x }
    """)
    )
    assert source is not None
    function = transfer_to_mir(source.functions[-1])
    anchor = function.entry().terminator()
    target = build_constant(function_of(anchor), source.functions[0])
    arguments = (target, function.entry().arguments[1])
    for _ in range(2):
        call = build_call(
            anchor.block,
            IntegerType(32),
            arguments,
            build_call_properties(
                ops.I_Call,
                {"function_type": source.functions[0].value_type, "num_arguments": 1},
            ),
        )
        assert call.name is ops.I_BuiltinCall
        assert isinstance(call.properties, BuiltinCallProperties)
        assert call.properties.callee_name == "llvm.bswap.i32"
        assert g.call_arguments(call) == [function.entry().arguments[1]]
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors


@pytest.mark.parametrize(
    ("line", "message"),
    [
        (
            'g.builtin_call [callee_name="ordinary"]',
            "LLVM intrinsic or target builtin callee_name",
        ),
        ("g.builtin_call []", "LLVM intrinsic or target builtin callee_name"),
        (
            'g.inline_asm_call [asm_string="text", constraints=b""]',
            "asm_string and constraints bytes",
        ),
        (
            'g.inline_asm_call [asm_string=b"", constraints=b"", side_effects=1]',
            "side_effects must be boolean",
        ),
    ],
)
def test_malformed_special_properties_are_rejected(line: str, message: str) -> None:
    with pytest.raises(ParseError, match=message):
        parse_mir_fragment(StringIO("func @f {\n  ^entry:\n    " + line + "\n}\n"))


def test_builtin_parameter_metadata_survives_without_declarations() -> None:
    source = parse(
        StringIO("""
        declare void @llvm.memset.p0.i64(ptr nocapture, i8, i64, i1)
        define void @f(ptr %p) {
          call void @llvm.memset.p0.i64(ptr %p, i8 0, i64 8, i1 false)
          ret void
        }
    """)
    )
    assert source is not None
    function = transfer_to_mir(source.functions[-1])
    assert function.module is not None and function.module.data is None
    output = StringIO()
    print_file(print_context(output), function.module)
    function = parse_mir(StringIO(output.getvalue())).functions[0]
    call = next(
        op for block in function for op in block if op.name is ops.I_BuiltinCall
    )
    assert _noncapturing(call, 0)


def test_assembly_callsite_guarantees_still_apply() -> None:
    source = parse(
        StringIO("""
        define ptr @pointer(ptr %p) {
          %r = call noalias nonnull ptr asm "", "=r,0"(ptr nocapture %p)
          ret ptr %r
        }
        define i8 @integer(i8 %x) {
          %r = call range(i8 0, 9) i8 asm "", "=q,0"(i8 %x)
          ret i8 %r
        }
    """)
    )
    assert source is not None
    function = transfer_to_mir(source.functions[0])
    call = next(
        op for block in function for op in block if op.name is ops.I_InlineAsmCall
    )
    ctx = SimplifyContext(function.data_layout, False, {})
    assert is_known_nonzero(ctx, g.result_value(call))
    assert is_noalias_call(g.result_value(call))
    assert _events(function.entry().arguments[1], 8) is not None
    function = transfer_to_mir(source.functions[1])
    call = next(
        op for block in function for op in block if op.name is ops.I_InlineAsmCall
    )
    ctx = SimplifyContext(function.data_layout, False, {})
    assert annotated_range(ctx, g.result_value(call)) == ConstantRange.non_empty(
        8, 0, 9
    )


def test_shared_call_metadata_is_typed_and_roundtrips() -> None:
    module = parse(
        StringIO("""
        declare fastcc i32 @ordinary(i32)
        define i32 @typed(i32 %x) {
          %r = tail call fastcc noundef i32 @ordinary(i32 noundef %x) #0
            [ "deopt"(i32 %x) ], !range !0
          ret i32 %r
        }
        attributes #0 = { nounwind willreturn }
        !0 = !{i32 0, i32 42}
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[-1])
    call = next(op for block in function for op in block if op.name is ops.I_Call)
    properties = g.call_properties(call)
    assert type(properties) is CallProperties
    assert isinstance(properties.function_type, FunctionType)
    assert properties.num_arguments == 1
    assert properties.calling_convention == 8
    assert properties.tail_kind is TailCallKind.TAIL
    assert [attribute.name for attribute in properties.attributes] == [
        "nounwind",
        "willreturn",
    ]
    assert properties.return_attributes[0].name == "noundef"
    assert properties.argument_attributes[0][0].name == "noundef"
    assert properties.bundles[0].tag == b"deopt"
    assert (properties.bundles[0].start, properties.bundles[0].end) == (2, 3)
    assert properties.range == (0, 42)
    assert function.module is not None
    out = StringIO()
    print_file(print_context(out), function.module)
    reparsed = parse_mir(StringIO(out.getvalue()))
    reparsed_call = next(
        op for block in reparsed.functions[0] for op in block if op.name is ops.I_Call
    )
    reparsed_properties = g.call_properties(reparsed_call)
    for item in fields(CallProperties):
        if item.init:
            assert getattr(reparsed_properties, item.name) == getattr(
                properties, item.name
            )
    repeated = StringIO()
    print_file(print_context(repeated), reparsed)
    assert repeated.getvalue() == out.getvalue()


def test_call_field_updates_do_not_create_generic_attribute_overlays() -> None:
    module = parse(StringIO(SOURCE))
    assert module is not None
    function = transfer_to_mir(module.functions[-1])
    call = next(
        op for block in function for op in block if op.name is ops.I_BuiltinCall
    )
    properties = g.call_properties(call)
    g.call_properties(call).flags = FLAG_NNAN
    assert call.properties is properties
    assert properties.flags == FLAG_NNAN
    with pytest.raises(AttributeError):
        call.properties.not_a_call_field = True  # ty: ignore[unresolved-attribute]


def test_builtin_schema_rejects_shared_base_without_identity() -> None:
    module = parse(StringIO(SOURCE))
    assert module is not None
    function = transfer_to_mir(module.functions[-1])
    call = next(
        op for block in function for op in block if op.name is ops.I_BuiltinCall
    )
    old = g.call_properties(call)
    call.properties = CallProperties(
        function_type=old.function_type, num_arguments=old.num_arguments
    )
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert len(ctx.errors) == 1
    assert "Wrong properties type" in ctx.errors[0]
    assert "BuiltinCallProperties" in ctx.errors[0]


@pytest.mark.parametrize(
    "opcode, identity",
    [
        ("g.call", ""),
        ("g.builtin_call", 'callee_name="llvm.sideeffect", '),
        ("g.inline_asm_call", 'asm_string=b"", constraints=b"", '),
    ],
)
def test_undeclared_call_metadata_is_rejected(opcode: str, identity: str) -> None:
    source = f"""func @invalid {{
  ^entry(%s:state):
    {opcode} [{identity}function_type=llvm<"void ()">, not_a_call_field=1]
    g.return
    > ^exit %s
  ^exit(%s1:state):
}}
"""
    with pytest.raises(
        ParseError, match="unexpected keyword argument 'not_a_call_field'"
    ):
        parse_mir_fragment(StringIO(source))
