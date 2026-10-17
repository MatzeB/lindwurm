"""The data block of a `.mi` file is the module's data, and the payloads of
its functions are that data's globals (doc/mir_self_contained.md)."""

from __future__ import annotations

from io import StringIO

import pytest

from isel.generic_ops import LLVMSource
from llvm_ir.constants import Constant
from llvm_ir.globals import GlobalVariable
from llvm_ir.thread_local import ThreadLocalMode
from mir.parse import ParseError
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
