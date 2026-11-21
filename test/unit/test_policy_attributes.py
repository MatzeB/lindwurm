"""check_attributes() accepts attributes without effect on code and refuses
those that ask for code we do not generate."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.function import Function
from llvm_parse.parser import parse
from x86.policy import UnsupportedAttributeError, check_attributes

SOURCE = """
target triple = "x86_64-unknown-linux-gnu"

define noalias ptr @alloc(i64 %n) #0 {
  ret ptr null
}

define void @guarded() #1 {
  ret void
}

attributes #0 = { nounwind allocsize(0) }
attributes #1 = { nounwind sspstrong }
"""


def function(name: str) -> Function:
    module = parse(StringIO(SOURCE))
    assert module is not None
    return next(f for f in module.functions if f.name == name)


def test_allocsize_has_no_effect() -> None:
    check_attributes(function("alloc"))


def test_stack_protector_refused() -> None:
    with pytest.raises(UnsupportedAttributeError, match="sspstrong"):
        check_attributes(function("guarded"))
