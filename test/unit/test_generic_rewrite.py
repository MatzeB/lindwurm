"""Generic MIR rewrites preserve SSA and state while expanding useful forms."""

from __future__ import annotations

from io import StringIO

from isel import generic_ops as ops
from isel.generic_rewrite import rewrite_generic_mir
from isel.llvm2mir import GeneratedSource, llvm2mir
from llvm_ir.instructions import FLAG_NSW, Predicate
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function


def test_gep_rewrites_to_scaled_pointer_add() -> None:
    module = parse(
        StringIO("""
        define ptr @f(ptr %base, i32 %index) {
          %address = getelementptr inbounds i32, ptr %base, i32 %index
          ret ptr %address
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    assert not any(op.name is ops.I_GetElementPtr for op in block)
    multiply = next(op for op in block if op.name is ops.I_Mul)
    ptr_add = next(op for op in block if op.name is ops.I_PtrAdd)
    assert isinstance(multiply.properties, GeneratedSource)
    assert multiply.properties.flags & FLAG_NSW
    assert ptr_add.operands[1].value is multiply.results[0]
    assert block.outs[0].operands[1].value is ptr_add.results[0]
    assert not rewrite_generic_mir(function, module.get_data_layout())
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_abs_rewrites_and_forwards_original_call_state() -> None:
    module = parse(
        StringIO("""
        declare i32 @llvm.abs.i32(i32, i1)
        define i32 @f(ptr %p, i32 %x) {
          store i32 1, ptr %p
          %wrapped = call i32 @llvm.abs.i32(i32 %x, i1 false)
          %poisoned = call i32 @llvm.abs.i32(i32 %wrapped, i1 true)
          ret i32 %poisoned
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    assert not any(op.name is ops.I_Call for op in block)
    assert len([op for op in block if op.name is ops.I_Freeze]) == 2
    compares = [op for op in block if op.name is ops.I_ICmp]
    assert len(compares) == 2
    assert all(
        isinstance(op.properties, GeneratedSource)
        and op.properties.predicate is Predicate.SLT
        for op in compares
    )
    subtractions = [op for op in block if op.name is ops.I_Sub]
    assert len(subtractions) == 2
    assert isinstance(subtractions[0].properties, GeneratedSource)
    assert isinstance(subtractions[1].properties, GeneratedSource)
    assert subtractions[0].properties.flags == 0
    assert subtractions[1].properties.flags == FLAG_NSW
    selects = [op for op in block if op.name is ops.I_Select]
    assert block.outs[0].operands[1].value is selects[-1].results[0]
    store = next(op for op in block if op.name is ops.I_Store)
    assert block.outs[0].operands[0].value is store.results[-1]
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_freeze_removes_only_proven_defined_inputs() -> None:
    module = parse(
        StringIO("""
        declare noundef i32 @defined()
        define i32 @f(i32 noundef %good, i32 %maybe) {
          %a = freeze i32 %good
          %b = freeze i32 %maybe
          %c = freeze i32 7
          %d = freeze i32 undef
          %e = freeze i32 poison
          %frozen_twice = freeze i32 %b
          %result = call noundef i32 @defined()
          %h = freeze i32 %result
          ret i32 %a
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1])
    assert rewrite_generic_mir(function, module.get_data_layout())
    block = function.entry()
    freezes = [op for op in block if op.name is ops.I_Freeze]
    assert len(freezes) == 3
    assert block.outs[0].operands[1].value is block.arguments[1]
    assert not rewrite_generic_mir(function, module.get_data_layout())
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_abs_generated_freeze_uses_noundef_parameter_proof() -> None:
    module = parse(
        StringIO("""
        declare i32 @llvm.abs.i32(i32, i1)
        define i32 @f(i32 noundef %value) {
          %result = call i32 @llvm.abs.i32(i32 %value, i1 false)
          ret i32 %result
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[-1])
    assert rewrite_generic_mir(function, module.get_data_layout())
    assert not any(op.name is ops.I_Freeze for op in function.entry())
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def test_freeze_definedness_follows_current_mir_operand() -> None:
    module = parse(
        StringIO("""
        define i32 @f(i32 noundef %defined, i32 %unknown) {
          %frozen = freeze i32 %defined
          ret i32 %frozen
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    freeze = next(op for op in function.entry() if op.name is ops.I_Freeze)
    freeze.operands[0].set(function.entry().arguments[2])
    rewrite_generic_mir(function, module.get_data_layout())
    assert freeze in function.entry().operations
    freeze.operands[0].set(function.entry().arguments[1])
    rewrite_generic_mir(function, module.get_data_layout())
    assert freeze not in function.entry().operations
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
