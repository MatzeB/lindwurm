"""Target expansions are visible, stateful MIR before ABI/legalization."""

from __future__ import annotations

from io import StringIO

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from llvm_parse.parser import parse
from mir.mistate import input_state
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.gen.instructions import LEA64rProperties
from x86.isel.abi_phases import ABIPlan, plan_x86_abi
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy


def test_resume_lowers_to_an_ordinary_call_and_unreachable() -> None:
    module = parse(
        StringIO("""
        define void @resume_exception(ptr %exception) {
            %pair = insertvalue {ptr, i32} undef, ptr %exception, 0
            resume {ptr, i32} %pair
        }
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    original = function.entry().terminator()
    incoming = input_state(original)
    assert lower_x86_mir(function, x86_policy(source))
    call = next(op for op in function.entry() if op.name is ops.I_Call)
    assert (
        g.operation(call.operands[0].value).props(ops.LLVMSourceProperties).value.name
        == "_Unwind_Resume"
    )
    assert input_state(call) is incoming
    assert function.entry().terminator().name is ops.I_Unreachable
    assert input_state(function.entry().terminator()) is call.results[-1]
    plan_x86_abi(function)
    assert isinstance(function.abi_plan, ABIPlan)
    assert call in function.abi_plan.calls
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    selected = lower_to_x86(source, x86_policy(source))
    check_function(context, selected)
    assert not context.errors


def test_nested_constant_expressions_are_lowered_before_selection() -> None:
    module = parse(
        StringIO("""
        @data = internal global [4 x i64] zeroinitializer
        define ptr @address() {
            ret ptr getelementptr ([4 x i64], ptr @data, i64 0, i64 3)
        }
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    assert lower_x86_mir(function, x86_policy(source))
    assert any(op.name is I_PtrAdd for block in function for op in block)
    assert not lower_x86_mir(function, x86_policy(source))
    selected = lower_to_x86(source, x86_policy(source))
    context = MIVerifyContext()
    check_function(context, selected)
    assert not context.errors
    addresses = [op for block in selected for op in block if op.name.name == "LEA64r"]
    assert len(addresses) == 1
    address = addresses[0].props(LEA64rProperties).src.address
    assert address is not None and address.offset == 24


def test_intrinsic_names_on_indirect_callees_do_not_trigger_expansion() -> None:
    module = parse(
        StringIO("""
        define void @f(ptr %llvm.memcpy.p0.p0.i64, ptr %dest, ptr %source) {
            call void %llvm.memcpy.p0.p0.i64(ptr %dest, ptr %source, i64 8, i1 false)
            ret void
        }
    """)
    )
    assert module is not None
    source = module.functions[0]
    function = llvm2mir(source)
    assert not lower_x86_mir(function, x86_policy(source))
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
