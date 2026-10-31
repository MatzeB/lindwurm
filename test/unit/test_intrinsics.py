"""Intrinsics take LLVM's attributes by their names, declared bare or not."""

from __future__ import annotations

from io import StringIO

from isel.llvm2mir import _parallel_read_call, _state_free_call
from llvm_ir.basic_block import Instruction
from llvm_ir.intrinsics import function_attributes, lookup_intrinsic
from llvm_parse.parser import parse

_MODULE = """
declare i32 @llvm.cttz.i32(i32, i1)
declare <4 x i32> @llvm.masked.load.v4i32.p0(ptr, <4 x i1>, <4 x i32>)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i32 @plain(i32) nounwind speculatable willreturn memory(none)
declare i32 @llvm.x86.bmi.bzhi.32(i32, i32)

define i32 @f(i32 %x, ptr %p, <4 x i1> %m) {
  %c = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  %l = call <4 x i32> @llvm.masked.load.v4i32.p0(ptr %p, <4 x i1> %m,
                                                 <4 x i32> zeroinitializer)
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr %p, i64 4, i1 false)
  %q = call i32 @plain(i32 %c)
  %z = call i32 @llvm.x86.bmi.bzhi.32(i32 %q, i32 3)
  ret i32 %z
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


def test_state_planning_reads_intrinsic_attributes() -> None:
    calls = _calls()
    assert _state_free_call(calls["c"])
    assert _state_free_call(calls["q"])
    # Reads and writes of memory and intrinsics that are not speculatable,
    # x86's among them, stay ordered.
    assert not _state_free_call(calls["l"])
    assert not _parallel_read_call(calls["l"])
    assert not _state_free_call(calls["z"])
