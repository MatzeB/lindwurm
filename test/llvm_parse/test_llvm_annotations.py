from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.instructions import Call
from llvm_ir.metadata_kinds import FIXED_METADATA_KIND_NAMES, MD_TBAA
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module

ANNOTATED_IR = """
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"
@message = constant [4 x i8] c" #1\\00", !custom !0
declare noundef i32 @callee(ptr captures(none) align 4) #0
define noundef range(i32 0, 100) i32 @"quoted #2"(
    ptr captures(none) align 4 %p) #0 !custom !0 {
entry:
  %x = load i32, ptr %p, align 4, !tbaa !0, !custom !1
  %y = call noundef range(i32 0, 100) i32 @callee(ptr align 4 %p)
       nounwind #1, !custom !0
  store i32 %y, ptr %p, align 4, !tbaa !0
  ret i32 %y, !custom !1
}
attributes #0 = { nounwind memory(argmem: readwrite) "key"=" #1" }
attributes #1 = { nounwind }
!llvm.ident = !{!0}
!0 = !{!"annotations #2", !1}
!1 = !{i32 1}
"""


def test_function_and_instruction_annotations_roundtrip() -> None:
    module = parse(StringIO(ANNOTATED_IR))
    assert module is not None
    function = module.symbols["quoted #2"]
    assert isinstance(function, Function)
    assert function.return_attributes == (
        Attribute("noundef"),
        Attribute("range", "i32 0, 100"),
    )
    assert function.arguments[0].attributes == (
        Attribute("captures", "none"),
        Attribute("align", 4),
    )
    assert function.attribute_groups == [module.attribute_groups[0]]
    assert function.metadata == [
        (len(FIXED_METADATA_KIND_NAMES), module.metadata_nodes[0])
    ]
    load, call, store, ret = function.basic_blocks[0].instructions
    assert load.metadata == [
        (MD_TBAA, module.metadata_nodes[0]),
        (len(FIXED_METADATA_KIND_NAMES), module.metadata_nodes[1]),
    ]
    assert store.metadata == [(MD_TBAA, module.metadata_nodes[0])]
    assert ret.metadata == [(len(FIXED_METADATA_KIND_NAMES), module.metadata_nodes[1])]
    assert isinstance(call, Call)
    assert call.return_attributes == function.return_attributes
    assert call.argument_attributes == ((Attribute("align", 4),),)
    assert call.attributes == (Attribute("nounwind"),)
    assert call.attribute_groups == [module.attribute_groups[1]]

    output = StringIO()
    print_module(print_context(output, module), module)
    printed = output.getvalue()
    assert 'c" #1\\00"' in printed
    assert "range(i32 0, 100)" in printed
    assert "captures(none) align 4" in printed
    assert "!tbaa !0, !custom !1" in printed
    assert '"key"=" #1"' in printed
    reparsed = parse(StringIO(printed))
    assert reparsed is not None
    second_output = StringIO()
    print_module(print_context(second_output, reparsed), reparsed)
    assert second_output.getvalue() == printed


def test_metadata_after_variable_length_operands() -> None:
    module = parse(
        StringIO("""
        define ptr @test(ptr %p) {
        entry:
          %stack = alloca i32, align 4, !custom !0, !other !0
          %next = getelementptr i32, ptr %p, i64 1, !custom !0, !other !0
          br label %exit, !custom !0
        exit:
          %value = phi ptr [%stack, %entry], !custom !0, !other !0
          ret ptr %value, !custom !0
        }
        !0 = !{}
    """)
    )
    assert module is not None
    function = module.functions[0]
    for block in function:
        for instruction in block:
            assert instruction.metadata[0] == (
                len(FIXED_METADATA_KIND_NAMES),
                module.metadata_nodes[0],
            )
            if not instruction.is_terminator:
                assert instruction.metadata[1] == (
                    len(FIXED_METADATA_KIND_NAMES) + 1,
                    module.metadata_nodes[0],
                )
    output = StringIO()
    print_module(print_context(output, module), module)
    assert parse(StringIO(output.getvalue())) is not None


@pytest.mark.parametrize(
    "source",
    [
        "define i32 @f() { ret i32 0, !custom !7 }",
        "define i32 @f() !custom !7 { ret i32 0 }",
    ],
)
def test_undefined_metadata_reference_is_rejected(source: str) -> None:
    assert parse(StringIO(source)) is None


@pytest.mark.parametrize(
    "source",
    [
        "declare i32 @f() #7",
        "define i32 @f() { %x = call i32 @g() #7 ret i32 %x } declare i32 @g()",
    ],
)
def test_undefined_attribute_group_is_an_empty_one(source: str) -> None:
    # As in LLVM, whose validateEndOfModule() merges the groups it finds and
    # skips the others; its own tests rely on that. Like LLVM, the printer
    # then writes neither the group nor references to it.
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    print_module(print_context(output, module), module)
    assert "#7" not in output.getvalue()
    assert parse(StringIO(output.getvalue())) is not None


def test_custom_kinds_follow_the_order_of_each_module() -> None:
    first = len(FIXED_METADATA_KIND_NAMES)
    for names in (("zeta", "alpha"), ("alpha", "zeta")):
        early, late = names
        module = parse(
            StringIO(f"""
            declare !{early} !0 void @f()
            define void @g() !{late} !0 {{
              ret void, !{early} !0
            }}
            !0 = !{{}}
        """)
        )
        assert module is not None
        declaration, definition = module.functions
        node = module.metadata_nodes[0]
        assert declaration.metadata == [(first, node)]
        assert definition.metadata == [(first + 1, node)]
        assert definition.basic_blocks[0].terminator().metadata == [(first, node)]
        assert module.metadata_kinds.name(first) == early
        assert module.metadata_kinds.name(first + 1) == late
        assert module.metadata_kinds.register("tbaa") == MD_TBAA == 1
        output = StringIO()
        print_module(print_context(output, module), module)
        assert f"!{early} !0" in output.getvalue()
        assert f"!{late} !0" in output.getvalue()
