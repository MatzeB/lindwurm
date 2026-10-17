"""The data block of a `.mi` file is the module's data, and the payloads of
its functions are that data's globals (doc/mir_self_contained.md)."""

from __future__ import annotations

from io import StringIO

import pytest

from cg_test import CGContext, cg_function
from isel.generic_ops import LLVMSource
from isel.llvm2mir import llvm2mir
from llvm_ir.constants import Constant
from llvm_ir.globals import GlobalVariable
from llvm_ir.thread_local import ThreadLocalMode
from llvm_parse.parser import parse
from mir.parse import ParseError
from passes.run import PassRunContext, pass_name
from x86.parse import parse_mir

HEADER = """target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"
data {
@counter = internal global i32 0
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
        if isinstance(operation.properties, LLVMSource)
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
    context = CGContext(
        out, {}, pass_context=PassRunContext(stop_after=pass_name(llvm2mir))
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
            if isinstance(operation.properties, LLVMSource)
            and isinstance(operation.properties.value, GlobalVariable)
        ]
        assert reparsed.data.symbols[payload.name] is payload
