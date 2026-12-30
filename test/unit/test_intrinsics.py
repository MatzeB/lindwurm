"""Intrinsics take LLVM's attributes by their names, declared bare or not."""

from __future__ import annotations

from io import StringIO

from isel.llvm2mir import _parallel_read_call, _state_free_call
from llvm_ir.basic_block import Instruction
from llvm_ir.intrinsics import function_attributes, lookup_intrinsic
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module

_MODULE = """
declare i32 @llvm.cttz.i32(i32, i1)
declare <4 x i32> @llvm.masked.load.v4i32.p0(ptr, <4 x i1>, <4 x i32>)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i32 @plain(i32) nounwind speculatable willreturn memory(none)
declare i32 @llvm.x86.bmi.bzhi.32(i32, i32)
declare i32 @llvm.ctpop.i32(i32) nounwind

define i32 @f(i32 %x, ptr %p, <4 x i1> %m) {
  %c = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  %l = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, <4 x i1> %m,
                                                 <4 x i32> zeroinitializer)
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr %p, i64 4, i1 false)
  %q = call i32 @plain(i32 %c)
  %z = call i32 @llvm.x86.bmi.bzhi.32(i32 %q, i32 3)
  %n = call i32 @llvm.ctpop.i32(i32 %z)
  ret i32 %n
}
"""


def _calls() -> dict[str, Instruction]:
    module = parse(StringIO(_MODULE))
    assert module is not None
    function = next(f for f in module.functions if f.name == "f")
    return {i.name: i for i in function.basic_blocks[0] if i.name}


def test_lookup_resolves_overloaded_names_as_llvm() -> None:
    assert lookup_intrinsic("llvm.cttz.i32") == "llvm.cttz"
    assert lookup_intrinsic("llvm.cttz") == "llvm.cttz"
    assert lookup_intrinsic("llvm.memcpy.p0.p0.i64") == "llvm.memcpy"
    assert lookup_intrinsic("llvm.memcpy.inline.p0.p0.i64") == "llvm.memcpy.inline"
    assert lookup_intrinsic("llvm.fma.f32") == "llvm.fma"
    assert lookup_intrinsic("llvm.fmuladd.v4f32") == "llvm.fmuladd"
    assert lookup_intrinsic("llvm.x86.bmi.bzhi.32") == "llvm.x86.bmi.bzhi.32"
    # A suffix on an intrinsic that is not overloaded names none.
    assert lookup_intrinsic("llvm.trap.i32") is None
    assert lookup_intrinsic("llvm.no.such.intrinsic") is None
    assert lookup_intrinsic("llvm.aarch64.isb") is None
    assert lookup_intrinsic("cttz") is None


def test_bare_declaration_gets_the_intrinsic_attributes() -> None:
    module = parse(StringIO(_MODULE))
    assert module is not None
    cttz = next(f for f in module.functions if f.name == "llvm.cttz.i32")
    assert cttz.attributes == () and cttz.attribute_groups == []
    names = {(a.name, a.argument) for a in function_attributes(cttz)}
    assert {
        ("nounwind", None),
        ("speculatable", None),
        ("willreturn", None),
        ("memory", "none"),
    } <= names
    plain = next(f for f in module.functions if f.name == "plain")
    assert {a.name for a in function_attributes(plain)} == {
        "nounwind",
        "speculatable",
        "willreturn",
        "memory",
    }


def test_declared_attributes_are_kept() -> None:
    module = parse(StringIO(_MODULE))
    assert module is not None
    ctpop = next(f for f in module.functions if f.name == "llvm.ctpop.i32")
    assert [a.name for a in function_attributes(ctpop)] == ["nounwind"]


def test_parser_assigns_llvm_attributes_on_request() -> None:
    module = parse(StringIO(_MODULE), llvm_intrinsic_attributes=True)
    assert module is not None
    functions = {f.name: f for f in module.functions}
    ctpop = functions["llvm.ctpop.i32"]
    assert {a.name for a in ctpop.attributes} >= {"speculatable", "willreturn"}
    assert ctpop.attribute_groups == []
    calls = {i.name: i for i in functions["f"].basic_blocks[0] if i.name}
    assert _state_free_call(calls["n"])
    # Other functions keep theirs, and the printer writes what was assigned.
    assert [a.name for a in functions["plain"].attributes] == [
        "nounwind",
        "speculatable",
        "willreturn",
        "memory",
    ]
    text = StringIO()
    print_module(print_context(text, module), module)
    memcpy = next(
        line for line in text.getvalue().splitlines() if "@llvm.memcpy" in line
    )
    assert memcpy.startswith("declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)")
    assert memcpy.endswith(" willreturn memory(argmem: readwrite)")


def test_state_planning_reads_intrinsic_attributes() -> None:
    calls = _calls()
    assert _state_free_call(calls["c"])
    assert _state_free_call(calls["q"])
    # Reads and writes of memory and intrinsics that are not speculatable,
    # x86's among them, stay ordered.
    assert not _state_free_call(calls["l"])
    assert not _parallel_read_call(calls["l"])
    assert not _state_free_call(calls["z"])
    # Declared attributes win, as clang writes those LLVM assigned.
    assert not _state_free_call(calls["n"])


def test_implicit_unary_overloads_follow_the_call_type() -> None:
    module = parse(
        StringIO("""
        define i16 @swap(i16 %x) {
          %a = call i32 @llvm.bswap.i16(i32 1)
          %b = call i16 @llvm.bswap.i32(i16 %x)
          ret i16 %b
        }
        define <2 x float> @abs(<2 x float> %x) {
          %a = call <2 x float> @llvm.fabs.f64(<2 x float> %x)
          ret <2 x float> %a
        }
    """)
    )
    assert module is not None
    out = StringIO()
    print_module(print_context(out, module), module)
    assert "call i32 @llvm.bswap.i32(" in out.getvalue()
    assert "call i16 @llvm.bswap.i16(" in out.getvalue()
    assert "call <2 x float> @llvm.fabs.v2f32(" in out.getvalue()
