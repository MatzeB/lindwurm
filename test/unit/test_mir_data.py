"""The data block of a `.mi` file is the module's data, and the payloads of
its functions are that data's globals (doc/mir_self_contained.md)."""

from __future__ import annotations

from io import StringIO

import pytest

from isel.generic_ops import I_Add, LLVMSourceProperties
from isel.llvm2mir import llvm2mir as transfer_pass
from llvm_ir.constants import Constant
from llvm_ir.function import Function
from llvm_ir.globals import GlobalVariable
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.transform import strip_definition
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from passes.driver import cg_function
from passes.run import PassRunContext, pass_name
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context
from x86.gen.features import X86Feature
from x86.isel import x86_select_instructions
from x86.isel.abi_phases import plan_x86_abi
from x86.parse import parse_mir
from x86.policy import function_policy

HEADER = """target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"
data {
@counter = internal global i32 0
@ordinary = alias i32, ptr @counter
@tls = external thread_local(initialexec) global i32
}
g = import generic
"""


def _payloads(body: str) -> list[object]:
    module = parse_mir(StringIO(HEADER + "func @f {\n^entry(%0:state):\n" + body))
    (function,) = module.functions
    return [
        operation.properties.value
        for operation in function.entry()
        if isinstance(operation.properties, LLVMSourceProperties)
    ]


def test_payloads_are_the_data_globals() -> None:
    direct, nested, tls = _payloads(
        "  %a:ptr = g.global [@counter]\n"
        '  %b:ptr = g.constant [constant="ptr getelementptr (i8, ptr @counter,'
        ' i64 4)"]\n'
        "  %c:ptr = g.thread_local [@tls]\n"
        "  g.return\n  > ^exit %0\n^exit(%1:state):\n}\n"
    )
    assert isinstance(direct, GlobalVariable) and direct.dso_local
    assert isinstance(nested, Constant) and nested.operands[0] is direct
    assert isinstance(tls, GlobalVariable)
    assert tls.thread_local_mode is ThreadLocalMode.INITIAL_EXEC


def test_tls_rejects_ordinary_alias() -> None:
    with pytest.raises(ParseError, match="@ordinary is not thread-local"):
        _payloads(
            "  %a:ptr = g.thread_local [@ordinary]\n"
            "  g.return\n  > ^exit %0\n^exit(%1:state):\n}\n"
        )


def test_data_globals_take_no_attributes() -> None:
    with pytest.raises(ParseError, match="in the data block"):
        _payloads(
            "  %a:ptr = g.global [@counter, dso_local=true]\n"
            "  g.return\n  > ^exit %0\n^exit(%1:state):\n}\n"
        )


def test_driver_writes_data_before_the_functions_that_need_it() -> None:
    module = parse(
        StringIO(
            "@a = global i32 1\n@b = global i32 2\n"
            "define ptr @f() { ret ptr @a }\n"
            "define ptr @g() { ret ptr @b }\n"
        )
    )
    assert module is not None
    out = StringIO()
    context = x86_context(
        out, {}, pass_context=PassRunContext(stop_after=pass_name(transfer_pass))
    )
    for number, function in enumerate(module.functions):
        cg_function(context, function, number)
    text = out.getvalue()
    assert text.count("data {") == 2
    assert text.index("@a = global") < text.index("func @f")
    assert text.index("func @f") < text.index("@b = global") < text.index("func @g")
    reparsed = parse_mir(StringIO(text))
    assert reparsed.data is not None
    assert {"a", "b"} <= reparsed.data.symbols.keys()
    for function in reparsed.functions:
        (payload,) = [
            operation.properties.value
            for operation in function.entry()
            if isinstance(operation.properties, LLVMSourceProperties)
            and isinstance(operation.properties.value, GlobalVariable)
        ]
        assert reparsed.data.symbols[payload.name] is payload


def test_policy_follows_from_attributes_and_module_flags() -> None:
    module = parse_mir(
        StringIO(
            'target triple = "x86_64-unknown-linux-gnu"\n'
            'target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"\n'
            "data {\n"
            "declare i32 @pers(...)\n"
            "!llvm.module.flags = !{!0}\n"
            '!0 = !{i32 8, !"PIC Level", i32 2}\n'
            "}\n"
            "g = import generic\n"
            "func @f {\n"
            '  attributes "target-cpu"="haswell" nounwind\n'
            "  personality ptr @pers\n"
            "  ^entry(%0:state):\n"
            "    g.return\n"
            "    > ^exit %0\n"
            "  ^exit(%1:state):\n"
            "}\n"
        )
    )
    (function,) = module.functions
    policy = function_policy(function)
    assert policy.target_cpu == "haswell"
    assert X86Feature.FeatureAVX2 in policy.features
    assert policy.shared_library
    # nounwind, but the personality asks for a table.
    assert policy.unwind_table
    assert module.data is not None
    assert function.personality is module.data.symbols["pers"]


def test_capture_before_selection_keeps_the_personality() -> None:
    module = parse(
        StringIO(
            "declare i32 @callee()\n"
            "declare i32 @__gxx_personality_v0(...)\n"
            "define void @f() personality ptr @__gxx_personality_v0 {\n"
            "  invoke i32 @callee() to label %done unwind label %pad\n"
            "done:\n  ret void\n"
            "pad:\n"
            "  %e = landingpad { ptr, i32 } cleanup\n"
            "  resume { ptr, i32 } %e\n"
            "}\n"
        )
    )
    assert module is not None
    out = StringIO()
    stop = PassRunContext(stop_before=pass_name(x86_select_instructions))
    cg_function(
        x86_context(out, {}, capture=True, pass_context=stop), module.functions[2], 0
    )
    assert "personality ptr @__gxx_personality_v0" in out.getvalue()
    (function,) = parse_mir(StringIO(out.getvalue())).functions
    plan_x86_abi(function)
    selected = x86_select_instructions(function, function_policy(function))
    assert selected.exceptions is not None
    assert selected.exceptions.personality == "__gxx_personality_v0"


def test_verifier_rejects_parts_of_llvm_functions() -> None:
    module = parse(
        StringIO("define i32 @f(i32 %x) {\n  %y = add i32 %x, 1\n  ret i32 %y\n}\n")
    )
    assert module is not None
    llvm_function = module.functions[0]
    function = llvm2mir(llvm_function)
    check = MIVerifyContext()
    check_function(check, function)
    assert not check.errors
    add = next(op for op in function.entry() if op.name is I_Add)
    add.properties = LLVMSourceProperties(llvm_function.basic_blocks[0].instructions[0])
    check_function(check, function)
    assert any("part of an LLVM function" in error for error in check.errors)


def test_strip_definition_leaves_a_declaration() -> None:
    module = parse(
        StringIO(
            "declare i32 @p(...)\n"
            "define i32 @f(i32 %x) nounwind personality ptr @p {\n"
            "  ret i32 %x\n"
            "}\n"
        )
    )
    assert module is not None
    function, personality = module.symbols["f"], module.symbols["p"]
    assert isinstance(function, Function)
    strip_definition(function)
    assert not function.basic_blocks and function.personality is None
    assert not personality.uses
    assert [a.name for a in function.attributes] == ["nounwind"]
