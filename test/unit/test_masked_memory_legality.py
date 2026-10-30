"""expand_masked_memory() keeps the calls its legality hook accepts."""

from __future__ import annotations

from io import StringIO

from isel import generic_ops as ops
from isel import matchers as g
from isel.masked_memory import (
    MaskedAccess,
    MaskedKind,
    expand_masked_memory,
    masked_kind,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import VectorType, typ_float
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir as llvm2mir

SOURCE = """
declare <8 x float> @llvm.masked.load.v8f32.p0(ptr, i32, <8 x i1>, <8 x float>)
declare void @llvm.masked.store.v8f32.p0(<8 x float>, ptr, i32, <8 x i1>)

define void @f(ptr %p, ptr %q, <8 x i1> %m) {
  %v = call <8 x float> @llvm.masked.load.v8f32.p0(ptr %p, i32 4, <8 x i1> %m,
                                                   <8 x float> poison)
  %w = call <8 x float> @llvm.masked.load.v8f32.p0(ptr %q, i32 32,
         <8 x i1> <i1 true, i1 true, i1 true, i1 true,
                   i1 true, i1 true, i1 true, i1 true>, <8 x float> poison)
  %s = fadd <8 x float> %v, %w
  call void @llvm.masked.store.v8f32.p0(<8 x float> %s, ptr %q, i32 4, <8 x i1> %m)
  ret void
}
"""

LAYOUT = DataLayout(b"e-m:e-p:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128")


def _function() -> MIFunction:
    module = parse(StringIO(SOURCE))
    assert module is not None
    (function,) = (f for f in module.functions if f.basic_blocks)
    return llvm2mir(function, layout=LAYOUT)


def _verify(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def _kinds(function: MIFunction) -> list[MaskedKind]:
    return [kind for block in function for op in block if (kind := masked_kind(op))]


def test_hook_keeps_accepted_calls_and_sees_each_access() -> None:
    function = _function()
    asked: list[MaskedAccess] = []

    def loads_only(access: MaskedAccess) -> bool:
        asked.append(access)
        return access.kind is MaskedKind.LOAD

    expand_masked_memory(function, loads_only)
    _verify(function)
    v8f32 = VectorType(typ_float, 8)
    # The load of every lane becomes a plain load without asking.
    assert asked == [
        MaskedAccess(MaskedKind.LOAD, v8f32, 4),
        MaskedAccess(MaskedKind.STORE, v8f32, 4),
    ]
    assert _kinds(function) == [MaskedKind.LOAD]
    loads = [op for block in function for op in block if op.name is ops.I_Load]
    assert [g.attr(op, "align") for op in loads] == [32]


def test_without_a_hook_every_call_expands() -> None:
    function = _function()
    expand_masked_memory(function)
    _verify(function)
    assert _kinds(function) == []
